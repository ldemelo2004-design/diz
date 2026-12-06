-- NEXUS durable message actions, reply, read cursor and unread counts.
alter table diz_private.messages add column edited_at timestamptz, add column deleted_at timestamptz,
 add column reply_to bigint references diz_private.messages(seq) on delete set null;
create table diz_private.read_cursors (
 conversation_id uuid not null references diz_private.conversations(id) on delete cascade,
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 last_seq bigint not null default 0, primary key(conversation_id,user_id)
);
alter table diz_private.read_cursors enable row level security;
revoke all on diz_private.read_cursors from public,anon,authenticated;
create function diz_private.nexus_messages(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; c diz_private.conversations; partner uuid; target_seq bigint; reply_seq bigint; body_text text; nonce_id uuid; result jsonb; seen bigint;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='list' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.last_at desc),'[]'::jsonb) into result from (
   select x.id,p.id as partner_id,p.display_name,p.username,m.body as last_body,coalesce(m.created_at,x.created_at) last_at,
   (select count(*) from diz_private.messages z where z.conversation_id=x.id and z.author<>actor and z.seq>coalesce(rc.last_seq,0) and z.deleted_at is null) as unread
   from diz_private.conversations x join public.diz_profiles p on p.id=case when x.a=actor then x.b else x.a end
   left join lateral(select body,created_at from diz_private.messages where conversation_id=x.id order by seq desc limit 1)m on true
   left join diz_private.read_cursors rc on rc.conversation_id=x.id and rc.user_id=actor
   where actor in(x.a,x.b) and diz_private.can_see(p.id) and (exists(select 1 from diz_private.archives ar where ar.conversation_id=x.id and ar.user_id=actor))=coalesce((p_data->>'archived')::boolean,false)
   order by coalesce(m.created_at,x.created_at) desc limit 100
  )r;return result;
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
  update diz_private.messages set body=body_text,edited_at=clock_timestamp() where conversation_id=cid and seq=target_seq and author=actor and deleted_at is null and created_at>clock_timestamp()-interval '15 minutes';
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
  select m.seq,m.author,m.body,m.created_at,m.edited_at,m.deleted_at,m.reply_to,reply.body as reply_body
  from diz_private.messages m left join diz_private.messages reply on reply.seq=m.reply_to and reply.conversation_id=m.conversation_id
  where m.conversation_id=cid order by m.seq desc limit 100
 )r;
 return result;
end $$;
create function public.nexus_messages(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.nexus_messages(p_action,p_data)$$;
revoke all on function public.nexus_messages(text,jsonb),diz_private.nexus_messages(text,jsonb) from public,anon,authenticated;
grant execute on function public.nexus_messages(text,jsonb),diz_private.nexus_messages(text,jsonb) to authenticated;
