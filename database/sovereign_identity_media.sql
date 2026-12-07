-- Preserve existing media; fail safely if excess slots appear before migration.
do $$begin if exists(select 1 from diz_private.profile_photos where slot>2) then raise exception 'Existing extra photos require recovery migration';end if;end$$;
alter table diz_private.profile_photos drop constraint profile_photos_slot_check;
alter table diz_private.profile_photos add constraint profile_photos_slot_check check(slot between 1 and 2);
create or replace function diz_private.ascension_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); target uuid; kind text; slot_no int; new_path text; old_path text; other_slot int; other_path text; result jsonb; meta jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 target:=coalesce(nullif(p_data->>'target_id','')::uuid,actor);
 if p_action='get' then
  if target<>actor and not diz_private.can_see(target) then raise exception 'Not authorized' using errcode='42501';end if;
  return jsonb_build_object('identity',(select object_path from diz_private.identity_photos where user_id=target),'gallery',(select coalesce(jsonb_agg(jsonb_build_object('slot',slot,'path',object_path) order by slot),'[]'::jsonb) from diz_private.profile_photos where user_id=target));
 end if;
 if target<>actor then raise exception 'Not authorized' using errcode='42501';end if;
 kind:=p_data->>'kind';slot_no:=(p_data->>'slot')::int;
 if kind is null or kind not in ('identity','gallery') or (kind='gallery' and (slot_no is null or slot_no not between 1 and 2)) then raise exception 'Invalid photo category';end if;
 perform pg_advisory_xact_lock(hashtextextended(actor::text,3719));
 if kind='identity' then select object_path into old_path from diz_private.identity_photos where user_id=actor;
 else select object_path into old_path from diz_private.profile_photos where user_id=actor and slot=slot_no;end if;
 if p_action='swap' then
  other_slot:=(p_data->>'other_slot')::int;
  if kind<>'gallery' or other_slot is null or other_slot not between 1 and 2 or other_slot=slot_no or old_path is null then raise exception 'Invalid gallery position';end if;
  if old_path is distinct from p_data->>'expected_path' then raise exception 'Revision conflict' using errcode='40001';end if;
  select object_path into other_path from diz_private.profile_photos where user_id=actor and slot=other_slot;
  if other_path is distinct from p_data->>'expected_other_path' then raise exception 'Revision conflict' using errcode='40001';end if;
  delete from diz_private.profile_photos where user_id=actor and slot in(slot_no,other_slot);
  insert into diz_private.profile_photos(user_id,slot,object_path) values(actor,other_slot,old_path);
  if other_path is not null then insert into diz_private.profile_photos(user_id,slot,object_path) values(actor,slot_no,other_path);end if;
  return diz_private.ascension_photos('get');
 end if;
 if p_action not in ('set','remove') then raise exception 'Invalid action';end if;
 if not (p_data?'expected_path') or old_path is distinct from p_data->>'expected_path' then raise exception 'Revision conflict' using errcode='40001';end if;
 if p_action='set' then
  new_path:=p_data->>'path';
  if new_path is null or new_path !~ ('^'||actor::text||'/[0-9a-f-]{36}[.]jpg$') then raise exception 'Invalid image';end if;
  select metadata into meta from storage.objects where bucket_id='diz-profile-photos' and name=new_path;
  if meta is null or lower(split_part(meta->>'mimetype',';',1)) is distinct from 'image/jpeg' or (meta->>'size')::int is null or (meta->>'size')::int not between 1 and (case when kind='identity' then 92160 else 184320 end) then raise exception 'Invalid image';end if;
  if new_path is distinct from old_path and (exists(select 1 from diz_private.identity_photos where object_path=new_path) or exists(select 1 from diz_private.profile_photos where object_path=new_path)) then raise exception 'Image already assigned';end if;
  if kind='identity' then insert into diz_private.identity_photos(user_id,object_path) values(actor,new_path) on conflict(user_id) do update set object_path=excluded.object_path,updated_at=now();update public.diz_profiles set avatar_url=new_path where id=actor;
  else insert into diz_private.profile_photos(user_id,slot,object_path) values(actor,slot_no,new_path) on conflict(user_id,slot) do update set object_path=excluded.object_path,updated_at=now();end if;
 else
  if kind='identity' then delete from diz_private.identity_photos where user_id=actor;update public.diz_profiles set avatar_url=null where id=actor;
  else delete from diz_private.profile_photos where user_id=actor and slot=slot_no;end if;
 end if;
 return jsonb_build_object('old_path',case when old_path=new_path then null else old_path end,'photos',diz_private.ascension_photos('get'));
end$$;

-- No arbitrary short username limit; ASCII identifiers, 256 byte technical ceiling.
alter table public.diz_profiles drop constraint diz_profiles_username_check;
alter table public.diz_profiles add constraint diz_profiles_username_check check(username ~ '^[a-z0-9_]+$' and octet_length(username) between 1 and 256);
create function diz_private.sovereign_username(p_action text,p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); desired text:=lower(btrim(p_data->>'username')); current_name text;
begin
 if actor is null or not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null) then raise exception 'Not authorized' using errcode='42501';end if;
 if desired is null or desired !~ '^[a-z0-9_]+$' or octet_length(desired)>256 or desired in ('admin','diz','support','moderator') then raise exception 'Invalid username' using errcode='22023';end if;
 if p_action='check' then return jsonb_build_object('available',not exists(select 1 from public.diz_profiles where username=desired and id<>actor));end if;
 if p_action<>'save' or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 select username into current_name from public.diz_profiles where id=actor for update;
 if current_name is distinct from p_data->>'expected' then raise exception 'Revision conflict' using errcode='40001';end if;
 update public.diz_profiles set username=desired,revision=revision+1 where id=actor;
 return jsonb_build_object('username',desired);
end$$;
create function public.sovereign_username(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.sovereign_username(p_action,p_data)$$;
revoke all on function public.sovereign_username(text,jsonb),diz_private.sovereign_username(text,jsonb) from public,anon,authenticated;
grant execute on function public.sovereign_username(text,jsonb),diz_private.sovereign_username(text,jsonb) to authenticated;
