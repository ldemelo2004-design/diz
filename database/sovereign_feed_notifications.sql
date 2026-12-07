-- Reuse the established notification center; feed subjects point to immutable post ids.
alter table diz_private.notifications drop constraint notifications_kind_check;
alter table diz_private.notifications add constraint notifications_kind_check check(kind in ('follow','request','accepted','message','continuation','support','feed_like','feed_reply','feed_repost','feed_quote','feed_mention'));
alter table diz_private.notifications add column post_ref bigint references diz_private.sovereign_posts(id) on delete cascade;
create table diz_private.sovereign_mentions(post_id bigint references diz_private.sovereign_posts(id) on delete cascade,target uuid references public.diz_profiles(id) on delete cascade,handle text not null,primary key(post_id,target));
alter table diz_private.sovereign_mentions enable row level security;
revoke all on diz_private.sovereign_mentions from public,anon,authenticated;
create function diz_private.sovereign_notify_post() returns trigger language plpgsql security definer set search_path='' as $$
declare target uuid; original bigint; handle_text text; kind_name text;
begin
 if new.parent_id is not null then
  select author into target from diz_private.sovereign_posts where id=new.parent_id;
  if target<>new.author then insert into diz_private.notifications(recipient,actor,kind,subject,post_ref) values(target,new.author,'feed_reply',md5('diz-feed:'||new.id::text)::uuid,new.id) on conflict do nothing;end if;
 end if;
 if new.quote_id is not null then
  select author into target from diz_private.sovereign_posts where id=new.quote_id;
  if target<>new.author then insert into diz_private.notifications(recipient,actor,kind,subject,post_ref) values(target,new.author,'feed_quote',md5('diz-feed:'||new.id::text)::uuid,new.id) on conflict do nothing;end if;
 end if;
 for handle_text in select distinct lower(m[1]) from regexp_matches(new.body,'@([A-Za-z0-9_]+)','g') m limit 10 loop
  select id into target from public.diz_profiles where username=handle_text;
  if target is not null and target<>new.author and diz_private.can_see(target) then
   insert into diz_private.sovereign_mentions values(new.id,target,handle_text) on conflict do nothing;
   insert into diz_private.notifications(recipient,actor,kind,subject,post_ref) values(target,new.author,'feed_mention',md5('diz-feed:'||new.id::text)::uuid,new.id) on conflict do nothing;
  end if;
 end loop;
 return new;
end$$;
create function diz_private.sovereign_notify_reaction() returns trigger language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
 if new.kind not in ('like','repost') then return new;end if;
 select author into target from diz_private.sovereign_posts where id=new.post_id;
 if target<>new.actor then
  insert into diz_private.notifications(recipient,actor,kind,subject,post_ref) values(target,new.actor,case when new.kind='like' then 'feed_like' else 'feed_repost' end,md5('diz-feed:'||new.post_id::text)::uuid,new.post_id) on conflict do nothing;
 end if;return new;
end$$;
revoke all on function diz_private.sovereign_notify_post(),diz_private.sovereign_notify_reaction() from public,anon,authenticated;
create trigger sovereign_post_notifications after insert on diz_private.sovereign_posts for each row execute function diz_private.sovereign_notify_post();
create trigger sovereign_reaction_notifications after insert on diz_private.sovereign_reactions for each row execute function diz_private.sovereign_notify_reaction();
create or replace function diz_private.nexus_social(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); target_id uuid; request_id uuid; conv_id uuid; req diz_private.requests; follows_out boolean; follows_in boolean; result jsonb; open_contact boolean;
begin
 if actor_id is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='connections' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.display_name),'[]'::jsonb) into result from (select p.id,p.display_name,p.username,p.avatar_url,exists(select 1 from diz_private.follows f2 where f2.actor=actor_id and f2.target=p.id) as following,exists(select 1 from diz_private.follows f3 where f3.actor=p.id and f3.target=actor_id) as follows_you from public.diz_profiles p where p.id<>actor_id and diz_private.can_see(p.id) and ((p_data->>'direction'='followers' and exists(select 1 from diz_private.follows f where f.actor=p.id and f.target=actor_id)) or (p_data->>'direction'='following' and exists(select 1 from diz_private.follows f where f.actor=actor_id and f.target=p.id))) order by p.display_name,p.id limit 100)r;return result;
 elsif p_action='counts' then
  return jsonb_build_object('followers',(select count(*) from diz_private.follows f where f.target=actor_id and diz_private.can_see(f.actor)),'following',(select count(*) from diz_private.follows f where f.actor=actor_id and diz_private.can_see(f.target)),'unread',(select count(*) from diz_private.notifications n where n.recipient=actor_id and n.read_at is null and diz_private.can_see(n.actor) and (n.post_ref is null or diz_private.sovereign_can_read(n.post_ref))));
 elsif p_action='request_summary' then
  return jsonb_build_object('incoming',(select count(*) from diz_private.requests q where q.recipient=actor_id and q.status='pending' and diz_private.can_see(q.sender)),'rows',diz_private.nexus_social('requests','{"direction":"incoming"}')||diz_private.nexus_social('requests','{"direction":"outgoing"}'));
 elsif p_action='requests' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.updated_at desc),'[]'::jsonb) into result from (
   select q.id,q.sender,q.recipient,q.updated_at,p.display_name,p.username,p.avatar_url,(q.recipient=actor_id) as incoming from diz_private.requests q join public.diz_profiles p on p.id=case when q.sender=actor_id then q.recipient else q.sender end
   where actor_id in(q.sender,q.recipient) and (coalesce(p_data->>'direction','all')='all' or (p_data->>'direction'='incoming' and q.recipient=actor_id) or (p_data->>'direction'='outgoing' and q.sender=actor_id)) and q.status='pending' and not diz_private.blocked(q.sender,q.recipient) and diz_private.can_see(p.id) order by q.updated_at desc limit 100
  )r;return result;
 elsif p_action='notifications' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (
   select n.id,n.kind,n.created_at,n.read_at,n.actor as actor_id,n.subject,n.post_ref,p.display_name,p.username from diz_private.notifications n join public.diz_profiles p on p.id=n.actor
   where n.recipient=actor_id and not diz_private.blocked(actor_id,n.actor) and diz_private.can_see(p.id) and (n.post_ref is null or diz_private.sovereign_can_read(n.post_ref)) order by n.created_at desc limit 100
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
  select * into req from diz_private.requests where id=request_id and (status='pending' or (p_action='accept' and status='accepted')) and ((p_action='cancel' and sender=actor_id) or (p_action in ('accept','decline') and recipient=actor_id));
  if req.id is null or diz_private.blocked(req.sender,req.recipient) then raise exception 'Not authorized' using errcode='42501';end if;
  if p_action='accept' then
   if not diz_private.can_see(req.sender) then raise exception 'Not authorized' using errcode='42501';end if;
   if req.status='accepted' then
    select id into conv_id from diz_private.conversations where a=least(req.sender,req.recipient) and b=greatest(req.sender,req.recipient);
    if conv_id is null then raise exception 'Not authorized' using errcode='42501';end if;
    update diz_private.notifications n set read_at=coalesce(n.read_at,now()) where n.recipient=actor_id and n.kind='request' and n.subject=req.id;
  return jsonb_build_object('ok',true,'conversation_id',conv_id);
   end if;
   insert into diz_private.conversations(a,b) values(least(req.sender,req.recipient),greatest(req.sender,req.recipient)) on conflict(a,b) do update set a=excluded.a returning id into conv_id;
   update diz_private.requests set status='accepted',updated_at=now() where status='pending' and ((sender=req.sender and recipient=req.recipient) or (sender=req.recipient and recipient=req.sender));
   insert into diz_private.notifications(recipient,actor,kind,subject) values(req.sender,actor_id,'accepted',conv_id) on conflict do nothing;
  else update diz_private.requests set status=case when p_action='cancel' then 'cancelled' else 'declined' end,updated_at=now() where id=req.id;end if;
  update diz_private.notifications n set read_at=coalesce(n.read_at,now()) where n.recipient=req.recipient and n.kind='request' and n.subject=req.id;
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
    update diz_private.requests set status='accepted',updated_at=now() where status='pending' and ((sender=actor_id and recipient=target_id) or (sender=target_id and recipient=actor_id));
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
