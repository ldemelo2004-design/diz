CREATE OR REPLACE FUNCTION diz_private.absolute_message_extra(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); cid uuid; c diz_private.conversations; partner uuid; item uuid; attachment_row diz_private.absolute_attachments; target_seq bigint; e text; mt text; byte_count int; meta jsonb; result jsonb; max_bytes int;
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
 select conv.* into c from diz_private.conversations conv where conv.id=cid and actor in(conv.a,conv.b);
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
  max_bytes:=case when mt='image/jpeg' then 184320 when mt like 'audio/%' then 192000 else 1572864 end;
  if item is null or byte_count is null or byte_count<1 or byte_count>max_bytes then raise exception 'Invalid media';end if;
  select * into attachment_row from diz_private.absolute_attachments where id=item and owner_id=actor and conversation_id=cid;
  if attachment_row.id is null then
   if (select count(*) from diz_private.absolute_attachments where owner_id=actor and created_at>clock_timestamp()-interval '1 hour')>=20 then raise exception 'Rate limited';end if;
   insert into diz_private.absolute_attachments(id,owner_id,conversation_id,path,mime,bytes) values(item,actor,cid,actor::text||'/'||item::text,mt,byte_count) returning * into attachment_row;
  end if;
  if attachment_row.mime<>mt or attachment_row.bytes<>byte_count or attachment_row.status<>'pending' or attachment_row.created_at<clock_timestamp()-interval '10 minutes' then raise exception 'Invalid reservation';end if;
  return jsonb_build_object('path',attachment_row.path);
 elsif p_action in ('commit','abandon') then
  item:=(p_data->>'id')::uuid;select * into attachment_row from diz_private.absolute_attachments where id=item and owner_id=actor and conversation_id=cid;
  if attachment_row.id is null then raise exception 'Not authorized' using errcode='42501';end if;
  if p_action='abandon' then update diz_private.absolute_attachments set status='revoked' where id=item and status='pending';return jsonb_build_object('path',attachment_row.path,'sent',attachment_row.status='sent');end if;
  if attachment_row.status='sent' then return jsonb_build_object('seq',attachment_row.message_seq);end if;
  if attachment_row.status<>'pending' or attachment_row.created_at<clock_timestamp()-interval '10 minutes' then raise exception 'Reservation expired';end if;
  select metadata into meta from storage.objects where bucket_id='diz-message-media' and name=attachment_row.path;
  if meta is null or lower(split_part(meta->>'mimetype',';',1)) is distinct from attachment_row.mime or (meta->>'size')::int is distinct from attachment_row.bytes then raise exception 'Invalid stored media';end if;
  insert into diz_private.messages(conversation_id,author,nonce,body) values(cid,actor,item,case when attachment_row.mime like 'image/%' then 'Fotografia' when attachment_row.mime like 'video/%' then 'Vídeo' else 'Áudio' end) returning seq into target_seq;
  update diz_private.absolute_attachments set status='sent',message_seq=target_seq where id=item;return jsonb_build_object('seq',target_seq);
 end if;
 raise exception 'Invalid action';
end$function$
;
