-- Authorized exact thread lookup, consistent avatar and notification targets, no attachment text edits.
create or replace function diz_private.nexus_messages(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; c diz_private.conversations; partner uuid; target_seq bigint; reply_seq bigint; body_text text; nonce_id uuid; result jsonb; seen bigint;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action in ('list','thread_get') then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.last_at desc),'[]'::jsonb) into result from (
   select x.id,p.id as partner_id,p.display_name,p.username,p.avatar_url,exists(select 1 from diz_private.archives ar where ar.conversation_id=x.id and ar.user_id=actor) as archived,m.body as last_body,coalesce(m.created_at,x.created_at) last_at,
   (select count(*) from diz_private.messages z where z.conversation_id=x.id and z.author<>actor and z.seq>coalesce(rc.last_seq,0) and z.deleted_at is null) as unread
   from diz_private.conversations x join public.diz_profiles p on p.id=case when x.a=actor then x.b else x.a end
   left join lateral(select body,created_at from diz_private.messages where conversation_id=x.id order by seq desc limit 1)m on true
   left join diz_private.read_cursors rc on rc.conversation_id=x.id and rc.user_id=actor
   where actor in(x.a,x.b) and diz_private.can_see(p.id) and ((p_action='list' and (exists(select 1 from diz_private.archives ar where ar.conversation_id=x.id and ar.user_id=actor))=coalesce((p_data->>'archived')::boolean,false)) or (p_action='thread_get' and x.id=(p_data->>'conversation_id')::uuid))
   order by coalesce(m.created_at,x.created_at) desc limit 100
  )r;return case when p_action='thread_get' then coalesce(result->0,'null'::jsonb) else result end;
 end if;
 cid:=(p_data->>'conversation_id')::uuid;
 perform pg_advisory_xact_lock(730186);
 select * into c from diz_private.conversations where id=cid and actor in(a,b);
 if c.id is null then raise exception 'Not authorized' using errcode='42501';end if;
 partner:=case when c.a=actor then c.b else c.a end;
 if not diz_private.can_see(partner) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='send' then
  body_text:=btrim(p_data->>'body');nonce_id:=(p_data->>'nonce')::uuid;reply_seq:=nullif(p_data->>'reply_to','')::bigint;
  if body_text is null or char_length(body_text) not between 1 and 2000 or nonce_id is null then raise exception 'Invalid message';end if;
  if reply_seq is not null and not exists(select 1 from diz_private.messages where conversation_id=cid and seq=reply_seq and deleted_at is null) then raise exception 'Invalid reply';end if;
  if (select count(*) from diz_private.messages where author=actor and created_at>clock_timestamp()-interval '10 seconds')>=15 then raise exception 'Rate limited';end if;
  insert into diz_private.messages(conversation_id,author,nonce,body,reply_to) values(cid,actor,nonce_id,body_text,reply_seq) on conflict(author,nonce) do nothing;
 elsif p_action='edit' then
  target_seq:=(p_data->>'seq')::bigint;body_text:=btrim(p_data->>'body');
  if body_text is null or char_length(body_text) not between 1 and 2000 then raise exception 'Invalid message';end if;
  update diz_private.messages set body=body_text,edited_at=clock_timestamp() where conversation_id=cid and seq=target_seq and author=actor and deleted_at is null and created_at>clock_timestamp()-interval '15 minutes' and not exists(select 1 from diz_private.absolute_attachments att where att.message_seq=target_seq and att.status='sent');
  if not found then raise exception 'Edit unavailable' using errcode='42501';end if;
 elsif p_action='delete' then
  target_seq:=(p_data->>'seq')::bigint;
  update diz_private.messages set body='Mensagem apagada',deleted_at=coalesce(deleted_at,clock_timestamp()) where conversation_id=cid and seq=target_seq and author=actor;
  if not found then raise exception 'Not authorized' using errcode='42501';end if;
 elsif p_action='archive' then insert into diz_private.archives(conversation_id,user_id) values(cid,actor) on conflict do nothing;
 elsif p_action='unarchive' then delete from diz_private.archives where conversation_id=cid and user_id=actor;
 elsif p_action is distinct from 'read' then raise exception 'Invalid action';end if;
 if p_action='read' and coalesce((p_data->>'mark_read')::boolean,false) then
  select coalesce(max(seq),0) into seen from diz_private.messages where conversation_id=cid;
  insert into diz_private.read_cursors(conversation_id,user_id,last_seq) values(cid,actor,seen) on conflict(conversation_id,user_id) do update set last_seq=greatest(diz_private.read_cursors.last_seq,excluded.last_seq);
 end if;
 select coalesce(jsonb_agg(to_jsonb(r) order by r.seq),'[]'::jsonb) into result from (
  select m.seq,m.author,m.body,m.created_at,m.edited_at,m.deleted_at,m.reply_to,reply.body as reply_body,(select jsonb_build_object('path',a.path,'mime',a.mime,'size',a.bytes) from diz_private.absolute_attachments a where a.message_seq=m.seq and a.status='sent' and m.deleted_at is null) as attachment,(select coalesce(jsonb_agg(jsonb_build_object('author',r.user_id,'emoji',r.emoji) order by r.user_id),'[]'::jsonb) from diz_private.absolute_reactions r where r.message_seq=m.seq and m.deleted_at is null) as reactions
  from diz_private.messages m left join diz_private.messages reply on reply.seq=m.reply_to and reply.conversation_id=m.conversation_id
  where m.conversation_id=cid and (p_action<>'read' or nullif(p_data->>'before','') is null or m.seq<(p_data->>'before')::bigint) order by m.seq desc limit 100
 )r;
 return result;
end $$;
create or replace function diz_private.nexus_social(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); target_id uuid; request_id uuid; conv_id uuid; req diz_private.requests; follows_out boolean; follows_in boolean; result jsonb; open_contact boolean;
begin
 if actor_id is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='connections' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.display_name),'[]'::jsonb) into result from (select p.id,p.display_name,p.username,p.avatar_url,exists(select 1 from diz_private.follows f2 where f2.actor=actor_id and f2.target=p.id) as following,exists(select 1 from diz_private.follows f3 where f3.actor=p.id and f3.target=actor_id) as follows_you from public.diz_profiles p where p.id<>actor_id and diz_private.can_see(p.id) and ((p_data->>'direction'='followers' and exists(select 1 from diz_private.follows f where f.actor=p.id and f.target=actor_id)) or (p_data->>'direction'='following' and exists(select 1 from diz_private.follows f where f.actor=actor_id and f.target=p.id))) order by p.display_name,p.id limit 100)r;return result;
 elsif p_action='counts' then
  return jsonb_build_object('followers',(select count(*) from diz_private.follows f where f.target=actor_id and diz_private.can_see(f.actor)),'following',(select count(*) from diz_private.follows f where f.actor=actor_id and diz_private.can_see(f.target)),'unread',(select count(*) from diz_private.notifications n where n.recipient=actor_id and n.read_at is null and diz_private.can_see(n.actor)));
 elsif p_action='requests' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.updated_at desc),'[]'::jsonb) into result from (
   select q.id,q.sender,q.recipient,q.updated_at,p.display_name,p.username,(q.recipient=actor_id) as incoming from diz_private.requests q join public.diz_profiles p on p.id=case when q.sender=actor_id then q.recipient else q.sender end
   where actor_id in(q.sender,q.recipient) and q.status='pending' and not diz_private.blocked(q.sender,q.recipient) and diz_private.can_see(p.id) order by q.updated_at desc limit 100
  )r;return result;
 elsif p_action='notifications' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (
   select n.id,n.kind,n.created_at,n.read_at,n.actor as actor_id,n.subject,p.display_name,p.username from diz_private.notifications n join public.diz_profiles p on p.id=n.actor
   where n.recipient=actor_id and not diz_private.blocked(actor_id,n.actor) and diz_private.can_see(p.id) order by n.created_at desc limit 100
  )r;return result;
 elsif p_action='read_notifications' then
  update diz_private.notifications set read_at=now() where recipient=actor_id and read_at is null;return jsonb_build_object('ok',true);
 elsif p_action='blocked' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.display_name),'[]'::jsonb) into result from (
   select p.id,p.display_name,p.username from diz_private.blocks b join public.diz_profiles p on p.id=b.target where b.actor=actor_id order by p.display_name limit 100
  )r;return result;
 end if;
 perform pg_advisory_xact_lock(730186);
 if p_action in ('accept','decline','cancel') then
  request_id:=(p_data->>'request_id')::uuid;
  select * into req from diz_private.requests where id=request_id and status='pending' and ((p_action='cancel' and sender=actor_id) or (p_action in ('accept','decline') and recipient=actor_id));
  if req.id is null or diz_private.blocked(req.sender,req.recipient) then raise exception 'Not authorized' using errcode='42501';end if;
  if p_action='accept' then
   if not diz_private.can_see(req.sender) then raise exception 'Not authorized' using errcode='42501';end if;
   insert into diz_private.conversations(a,b) values(least(req.sender,req.recipient),greatest(req.sender,req.recipient)) on conflict(a,b) do update set a=excluded.a returning id into conv_id;
   update diz_private.requests set status='accepted',updated_at=now() where (sender=req.sender and recipient=req.recipient) or (sender=req.recipient and recipient=req.sender);
   insert into diz_private.notifications(recipient,actor,kind,subject) values(req.sender,actor_id,'accepted',req.id) on conflict do nothing;
  else update diz_private.requests set status=case when p_action='cancel' then 'cancelled' else 'declined' end,updated_at=now() where id=req.id;end if;
  return jsonb_build_object('ok',true,'conversation_id',conv_id);
 end if;
 target_id:=(p_data->>'target_id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'Invalid target';end if;
 if p_action='unblock' then delete from diz_private.blocks where actor=actor_id and target=target_id;return jsonb_build_object('ok',true);end if;
 if not diz_private.can_see(target_id) then raise exception 'Not authorized' using errcode='42501';end if;
 select exists(select 1 from diz_private.follows where actor=actor_id and target=target_id),exists(select 1 from diz_private.follows where actor=target_id and target=actor_id) into follows_out,follows_in;
 select id into conv_id from diz_private.conversations where a=least(actor_id,target_id) and b=greatest(actor_id,target_id);
 select coalesce((select allow_unknown from diz_private.preferences where user_id=target_id),false) into open_contact;
 if p_action='follow' then
  if not follows_out then
   if (select count(*) from diz_private.follows where actor=actor_id and created_at>clock_timestamp()-interval '1 hour')>=40 then raise exception 'Rate limited';end if;
   insert into diz_private.follows(actor,target) values(actor_id,target_id);
   insert into diz_private.notifications(recipient,actor,kind,subject) values(target_id,actor_id,'follow',actor_id) on conflict do nothing;
  end if;follows_out:=true;
 elsif p_action='unfollow' then delete from diz_private.follows where actor=actor_id and target=target_id;follows_out:=false;
 elsif p_action='contact' then
  if conv_id is null then
   if open_contact or (follows_out and follows_in) then
    insert into diz_private.conversations(a,b) values(least(actor_id,target_id),greatest(actor_id,target_id)) on conflict(a,b) do update set a=excluded.a returning id into conv_id;
    update diz_private.requests set status='accepted',updated_at=now() where (sender=actor_id and recipient=target_id) or (sender=target_id and recipient=actor_id);
   else
    select * into req from diz_private.requests where sender=actor_id and recipient=target_id;
    if req.id is not null and req.status='pending' then return jsonb_build_object('request_pending',true);end if;
    if req.id is not null and req.updated_at>clock_timestamp()-interval '24 hours' then raise exception 'Request cooldown';end if;
    if (select count(*) from diz_private.requests where sender=actor_id and updated_at>clock_timestamp()-interval '1 hour')>=15 then raise exception 'Rate limited';end if;
    insert into diz_private.requests(sender,recipient) values(actor_id,target_id) on conflict(sender,recipient) do update set status='pending',updated_at=now() returning id into request_id;
    insert into diz_private.notifications(recipient,actor,kind,subject) values(target_id,actor_id,'request',request_id) on conflict(recipient,actor,kind,subject) do update set read_at=null,created_at=now();
    return jsonb_build_object('request_pending',true);
   end if;
  end if;
 elsif p_action is distinct from 'status' then raise exception 'Invalid action';end if;
 return jsonb_build_object('following',follows_out,'follows_you',follows_in,'friends',follows_out and follows_in,'conversation_id',conv_id,'can_contact',open_contact or (follows_out and follows_in) or conv_id is not null,'request_pending',exists(select 1 from diz_private.requests where sender=actor_id and recipient=target_id and status='pending'));
end $$;
