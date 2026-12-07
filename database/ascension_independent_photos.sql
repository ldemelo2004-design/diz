-- ASCENSION: distinct identity and featured media. Preserve legacy gallery table name for export compatibility.
create table diz_private.identity_photos(user_id uuid primary key references public.diz_profiles(id) on delete cascade,object_path text not null unique,updated_at timestamptz not null default now());
alter table diz_private.identity_photos enable row level security;
revoke all on diz_private.identity_photos from public,anon,authenticated;
do $$begin
 if exists(select 1 from public.diz_profiles p left join diz_private.profile_photos f on f.user_id=p.id and f.slot=0 where p.avatar_url is not null and p.avatar_url is distinct from f.object_path) then raise exception 'Legacy avatar conflict; manual reconciliation required';end if;
end$$;
insert into diz_private.identity_photos(user_id,object_path) select user_id,object_path from diz_private.profile_photos where slot=0;
update public.diz_profiles p set avatar_url=i.object_path from diz_private.identity_photos i where p.id=i.user_id and p.avatar_url is distinct from i.object_path;
delete from diz_private.profile_photos where slot=0;
alter table diz_private.profile_photos drop constraint profile_photos_slot_check;
alter table diz_private.profile_photos add constraint profile_photos_slot_check check(slot between 1 and 4);
alter table diz_private.profile_photos add column updated_at timestamptz not null default now();
create or replace function diz_private.nexus_photo_visible(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and diz_private.is_onboarded() and (exists(select 1 from diz_private.profile_photos where object_path=p_path and (user_id=auth.uid() or diz_private.can_see(user_id))) or exists(select 1 from diz_private.identity_photos where object_path=p_path and (user_id=auth.uid() or diz_private.can_see(user_id))))
$$;
create function diz_private.ascension_photo_unreferenced(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and split_part(p_path,'/',1)=auth.uid()::text and not exists(select 1 from diz_private.identity_photos where object_path=p_path) and not exists(select 1 from diz_private.profile_photos where object_path=p_path)
$$;
revoke all on function diz_private.ascension_photo_unreferenced(text) from public,anon,authenticated;
grant execute on function diz_private.ascension_photo_unreferenced(text) to authenticated;
drop policy nexus_photo_delete on storage.objects;
create policy nexus_photo_delete on storage.objects for delete to authenticated using(bucket_id='diz-profile-photos' and diz_private.ascension_photo_unreferenced(name));
create function diz_private.ascension_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if kind is null or kind not in ('identity','gallery') or (kind='gallery' and (slot_no is null or slot_no not between 1 and 4)) then raise exception 'Invalid photo category';end if;
 perform pg_advisory_xact_lock(hashtextextended(actor::text,3719));
 if kind='identity' then select object_path into old_path from diz_private.identity_photos where user_id=actor;
 else select object_path into old_path from diz_private.profile_photos where user_id=actor and slot=slot_no;end if;
 if p_action='swap' then
  other_slot:=(p_data->>'other_slot')::int;
  if kind<>'gallery' or other_slot is null or other_slot not between 1 and 4 or other_slot=slot_no or old_path is null then raise exception 'Invalid gallery position';end if;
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
  if meta is null or lower(split_part(meta->>'mimetype',';',1)) is distinct from 'image/jpeg' or (meta->>'size')::int is null or (meta->>'size')::int not between 1 and 524288 then raise exception 'Invalid image';end if;
  if new_path is distinct from old_path and (exists(select 1 from diz_private.identity_photos where object_path=new_path) or exists(select 1 from diz_private.profile_photos where object_path=new_path)) then raise exception 'Image already assigned';end if;
  if kind='identity' then insert into diz_private.identity_photos(user_id,object_path) values(actor,new_path) on conflict(user_id) do update set object_path=excluded.object_path,updated_at=now();update public.diz_profiles set avatar_url=new_path where id=actor;
  else insert into diz_private.profile_photos(user_id,slot,object_path) values(actor,slot_no,new_path) on conflict(user_id,slot) do update set object_path=excluded.object_path,updated_at=now();end if;
 else
  if kind='identity' then delete from diz_private.identity_photos where user_id=actor;update public.diz_profiles set avatar_url=null where id=actor;
  else delete from diz_private.profile_photos where user_id=actor and slot=slot_no;end if;
 end if;
 return jsonb_build_object('old_path',case when old_path=new_path then null else old_path end,'photos',diz_private.ascension_photos('get'));
end$$;
create function public.ascension_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.ascension_photos(p_action,p_data)$$;
revoke all on function public.ascension_photos(text,jsonb),diz_private.ascension_photos(text,jsonb) from public,anon,authenticated;
grant execute on function public.ascension_photos(text,jsonb),diz_private.ascension_photos(text,jsonb) to authenticated;
-- Compatibility for existing cached clients, with current ownership/revision checks.
create or replace function diz_private.nexus_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare current_photos jsonb; slot_no int; old_path text; adapted jsonb;
begin
 current_photos:=diz_private.ascension_photos('get',p_data);
 if p_action='get' then return (case when current_photos->>'identity' is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('slot',0,'path',current_photos->>'identity')) end)||(current_photos->'gallery');end if;
 slot_no:=(p_data->>'slot')::int;
 if slot_no is null or slot_no not between 0 and 3 then raise exception 'Invalid legacy slot';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,3719));
 current_photos:=diz_private.ascension_photos('get',p_data);
 if slot_no=0 then old_path:=current_photos->>'identity';else select v->>'path' into old_path from jsonb_array_elements(current_photos->'gallery') v where (v->>'slot')::int=slot_no;end if;
 adapted:=p_data||jsonb_build_object('kind',case when slot_no=0 then 'identity' else 'gallery' end,'expected_path',old_path);
 return diz_private.ascension_photos(p_action,adapted);
end$$;
