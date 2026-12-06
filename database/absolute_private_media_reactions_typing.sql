insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('diz-message-media','diz-message-media',false,8388608,array['image/jpeg','video/mp4','video/webm','audio/webm','audio/mp4','audio/ogg','audio/mpeg']);
create table diz_private.absolute_attachments(id uuid primary key,owner_id uuid not null references public.diz_profiles(id) on delete cascade,conversation_id uuid not null references diz_private.conversations(id) on delete cascade,path text not null unique,mime text not null check(mime in ('image/jpeg','video/mp4','video/webm','audio/webm','audio/mp4','audio/ogg','audio/mpeg')),bytes int not null check(bytes between 1 and 8388608),status text not null default 'pending' check(status in ('pending','sent','revoked')),message_seq bigint unique references diz_private.messages(seq) on delete set null,created_at timestamptz not null default now());
create index absolute_attachment_owner on diz_private.absolute_attachments(owner_id,created_at desc);
create table diz_private.absolute_reactions(message_seq bigint not null references diz_private.messages(seq) on delete cascade,user_id uuid not null references public.diz_profiles(id) on delete cascade,emoji text not null check(emoji in ('❤️','👍','😂','😮','😢')),primary key(message_seq,user_id));
create table diz_private.absolute_typing(conversation_id uuid not null references diz_private.conversations(id) on delete cascade,user_id uuid not null references public.diz_profiles(id) on delete cascade,updated_at timestamptz not null default now(),primary key(conversation_id,user_id));
create table diz_private.absolute_read_privacy(user_id uuid primary key references public.diz_profiles(id) on delete cascade,enabled boolean not null default false);
alter table diz_private.absolute_attachments enable row level security;
alter table diz_private.absolute_reactions enable row level security;
alter table diz_private.absolute_typing enable row level security;
alter table diz_private.absolute_read_privacy enable row level security;
revoke all on diz_private.absolute_attachments,diz_private.absolute_reactions,diz_private.absolute_typing,diz_private.absolute_read_privacy from public,anon,authenticated;
create function diz_private.absolute_media_access(p_path text,p_action text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and diz_private.is_onboarded() and exists(
 select 1 from diz_private.absolute_attachments a join diz_private.conversations c on c.id=a.conversation_id where a.path=p_path and
 ((p_action='insert' and a.owner_id=auth.uid() and a.status='pending' and a.created_at>now()-interval '10 minutes' and diz_private.can_see(case when c.a=auth.uid() then c.b else c.a end))
 or (p_action='delete' and a.owner_id=auth.uid() and a.status<>'sent')
 or (p_action='select' and ((a.owner_id=auth.uid() and a.status<>'sent') or (a.status='sent' and auth.uid() in(c.a,c.b) and diz_private.can_see(case when c.a=auth.uid() then c.b else c.a end))))))
$$;
revoke all on function diz_private.absolute_media_access(text,text) from public,anon,authenticated;
grant execute on function diz_private.absolute_media_access(text,text) to authenticated;
create policy absolute_media_insert on storage.objects for insert to authenticated with check(bucket_id='diz-message-media' and diz_private.absolute_media_access(name,'insert'));
create policy absolute_media_select on storage.objects for select to authenticated using(bucket_id='diz-message-media' and diz_private.absolute_media_access(name,'select'));
create policy absolute_media_delete on storage.objects for delete to authenticated using(bucket_id='diz-message-media' and diz_private.absolute_media_access(name,'delete'));
create function diz_private.absolute_message_extra(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; c diz_private.conversations; partner uuid; item uuid; a diz_private.absolute_attachments; target_seq bigint; e text; mt text; byte_count int; meta jsonb; result jsonb; max_bytes int;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='read_privacy' then return jsonb_build_object('enabled',coalesce((select enabled from diz_private.absolute_read_privacy where user_id=actor),false));end if;
 if p_action='read_privacy_save' then
  if jsonb_typeof(p_data->'enabled') is distinct from 'boolean' then raise exception 'Invalid setting';end if;
  insert into diz_private.absolute_read_privacy(user_id,enabled) values(actor,(p_data->>'enabled')::boolean) on conflict(user_id) do update set enabled=excluded.enabled;
  return jsonb_build_object('enabled',(p_data->>'enabled')::boolean);
 end if;
 if p_action='cleanup' then select coalesce(jsonb_agg(path),'[]'::jsonb) into result from diz_private.absolute_attachments where owner_id=actor and (status='revoked' or (status='pending' and created_at<clock_timestamp()-interval '10 minutes'));return result;end if;
 cid:=(p_data->>'conversation_id')::uuid;
 perform pg_advisory_xact_lock(730186);
 select * into c from diz_private.conversations where id=cid and actor in(a,b);
 if c.id is null then raise exception 'Not authorized' using errcode='42501';end if;
 partner:=case when c.a=actor then c.b else c.a end;
 if not diz_private.can_see(partner) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='typing' then
  if (p_data->>'active')::boolean then insert into diz_private.absolute_typing(conversation_id,user_id) values(cid,actor) on conflict(conversation_id,user_id) do update set updated_at=now();else delete from diz_private.absolute_typing where conversation_id=cid and user_id=actor;end if;
  return jsonb_build_object('ok',true);
 elsif p_action='status' then
  return jsonb_build_object('typing',exists(select 1 from diz_private.absolute_typing where conversation_id=cid and user_id=partner and updated_at>clock_timestamp()-interval '6 seconds'),'read_seq',case when coalesce((select enabled from diz_private.absolute_read_privacy where user_id=partner),false) then (select last_seq from diz_private.read_cursors where conversation_id=cid and user_id=partner) else null end);
 elsif p_action='react' then
  target_seq:=(p_data->>'seq')::bigint;e:=nullif(p_data->>'emoji','');
  if not exists(select 1 from diz_private.messages where conversation_id=cid and seq=target_seq and deleted_at is null) then raise exception 'Not authorized' using errcode='42501';end if;
  if e is null then delete from diz_private.absolute_reactions where message_seq=target_seq and user_id=actor;
  else insert into diz_private.absolute_reactions(message_seq,user_id,emoji) values(target_seq,actor,e) on conflict(message_seq,user_id) do update set emoji=excluded.emoji;end if;
  return jsonb_build_object('ok',true);
 elsif p_action='reserve' then
  item:=(p_data->>'id')::uuid;mt:=p_data->>'mime';byte_count:=(p_data->>'bytes')::int;
  max_bytes:=case when mt='image/jpeg' then 524288 when mt like 'audio/%' then 2097152 else 8388608 end;
  if item is null or byte_count is null or byte_count<1 or byte_count>max_bytes then raise exception 'Invalid media';end if;
  select * into a from diz_private.absolute_attachments where id=item and owner_id=actor and conversation_id=cid;
  if a.id is null then
   if (select count(*) from diz_private.absolute_attachments where owner_id=actor and created_at>clock_timestamp()-interval '1 hour')>=20 then raise exception 'Rate limited';end if;
   insert into diz_private.absolute_attachments(id,owner_id,conversation_id,path,mime,bytes) values(item,actor,cid,actor::text||'/'||item::text,mt,byte_count) returning * into a;
  end if;
  if a.mime<>mt or a.bytes<>byte_count or a.status<>'pending' or a.created_at<clock_timestamp()-interval '10 minutes' then raise exception 'Invalid reservation';end if;
  return jsonb_build_object('path',a.path);
 elsif p_action in ('commit','abandon') then
  item:=(p_data->>'id')::uuid;select * into a from diz_private.absolute_attachments where id=item and owner_id=actor and conversation_id=cid;
  if a.id is null then raise exception 'Not authorized' using errcode='42501';end if;
  if p_action='abandon' then update diz_private.absolute_attachments set status='revoked' where id=item and status='pending';return jsonb_build_object('path',a.path,'sent',a.status='sent');end if;
  if a.status='sent' then return jsonb_build_object('seq',a.message_seq);end if;
  if a.status<>'pending' or a.created_at<clock_timestamp()-interval '10 minutes' then raise exception 'Reservation expired';end if;
  select metadata into meta from storage.objects where bucket_id='diz-message-media' and name=a.path;
  if meta is null or lower(split_part(meta->>'mimetype',';',1)) is distinct from a.mime or (meta->>'size')::int is distinct from a.bytes then raise exception 'Invalid stored media';end if;
  insert into diz_private.messages(conversation_id,author,nonce,body) values(cid,actor,item,case when a.mime like 'image/%' then 'Fotografia' when a.mime like 'video/%' then 'Vídeo' else 'Áudio' end) returning seq into target_seq;
  update diz_private.absolute_attachments set status='sent',message_seq=target_seq where id=item;return jsonb_build_object('seq',target_seq);
 end if;
 raise exception 'Invalid action';
end$$;
create function public.absolute_message_extra(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.absolute_message_extra(p_action,p_data)$$;
revoke all on function diz_private.absolute_message_extra(text,jsonb),public.absolute_message_extra(text,jsonb) from public,anon,authenticated;
grant execute on function diz_private.absolute_message_extra(text,jsonb),public.absolute_message_extra(text,jsonb) to authenticated;
create function diz_private.absolute_message_deleted() returns trigger language plpgsql security definer set search_path='' as $$begin if new.deleted_at is not null and old.deleted_at is null then update diz_private.absolute_attachments set status='revoked' where message_seq=new.seq;delete from diz_private.absolute_reactions where message_seq=new.seq;end if;return new;end$$;
revoke all on function diz_private.absolute_message_deleted() from public,anon,authenticated;
create trigger absolute_message_deleted after update of deleted_at on diz_private.messages for each row execute function diz_private.absolute_message_deleted();
create or replace function diz_private.nexus_messages(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
  select m.seq,m.author,m.body,m.created_at,m.edited_at,m.deleted_at,m.reply_to,reply.body as reply_body,(select jsonb_build_object('path',a.path,'mime',a.mime,'size',a.bytes) from diz_private.absolute_attachments a where a.message_seq=m.seq and a.status='sent' and m.deleted_at is null) as attachment,(select coalesce(jsonb_agg(jsonb_build_object('author',r.user_id,'emoji',r.emoji) order by r.user_id),'[]'::jsonb) from diz_private.absolute_reactions r where r.message_seq=m.seq and m.deleted_at is null) as reactions
  from diz_private.messages m left join diz_private.messages reply on reply.seq=m.reply_to and reply.conversation_id=m.conversation_id
  where m.conversation_id=cid and (p_action<>'read' or nullif(p_data->>'before','') is null or m.seq<(p_data->>'before')::bigint) order by m.seq desc limit 100
 )r;
 return result;
end $$;
