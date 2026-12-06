-- DIZ-only private image storage. No unrestricted public URLs.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('diz-profile-photos','diz-profile-photos',false,524288,array['image/jpeg']);
create table diz_private.profile_photos (
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 slot integer not null check(slot between 0 and 3), object_path text not null unique,
 primary key(user_id,slot)
);
alter table diz_private.profile_photos enable row level security;
revoke all on diz_private.profile_photos from public,anon,authenticated;
create function diz_private.nexus_photo_visible(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from diz_private.profile_photos where object_path=p_path and (user_id=auth.uid() or diz_private.can_see(user_id)))
$$;
revoke all on function diz_private.nexus_photo_visible(text) from public,anon,authenticated;
grant execute on function diz_private.nexus_photo_visible(text) to authenticated;
create policy nexus_photo_insert on storage.objects for insert to authenticated with check(bucket_id='diz-profile-photos' and (storage.foldername(name))[1]=auth.uid()::text and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$' and diz_private.is_onboarded());
create policy nexus_photo_select on storage.objects for select to authenticated using(bucket_id='diz-profile-photos' and ((storage.foldername(name))[1]=auth.uid()::text or diz_private.nexus_photo_visible(name)));
create policy nexus_photo_delete on storage.objects for delete to authenticated using(bucket_id='diz-profile-photos' and (storage.foldername(name))[1]=auth.uid()::text);
create function diz_private.nexus_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); target uuid; slot_no int; path text; old_path text; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 target:=coalesce(nullif(p_data->>'target_id','')::uuid,actor);
 if p_action='get' then
  if target<>actor and not diz_private.can_see(target) then raise exception 'Not authorized' using errcode='42501';end if;
  select coalesce(jsonb_agg(jsonb_build_object('slot',slot,'path',object_path) order by slot),'[]'::jsonb) into result from diz_private.profile_photos where user_id=target;
  return result;
 end if;
 if target<>actor then raise exception 'Not authorized' using errcode='42501';end if;
 slot_no:=(p_data->>'slot')::int;
 if slot_no is null or slot_no not between 0 and 3 then raise exception 'Invalid slot';end if;
 perform pg_advisory_xact_lock(hashtextextended(actor::text,3719));
 select object_path into old_path from diz_private.profile_photos where user_id=actor and slot=slot_no;
 if p_action='set' then
  path:=p_data->>'path';
  if path is null or path !~ ('^'||actor::text||'/[0-9a-f-]{36}\.jpg$') or not exists(select 1 from storage.objects where bucket_id='diz-profile-photos' and name=path) then raise exception 'Invalid image';end if;
  insert into diz_private.profile_photos(user_id,slot,object_path) values(actor,slot_no,path) on conflict(user_id,slot) do update set object_path=excluded.object_path;
  if slot_no=0 then update public.diz_profiles set avatar_url=path where id=actor;end if;
 elsif p_action='remove' then
  delete from diz_private.profile_photos where user_id=actor and slot=slot_no;
  if slot_no=0 then update public.diz_profiles set avatar_url=null where id=actor;end if;
 else raise exception 'Invalid action';end if;
 return jsonb_build_object('old_path',case when old_path=path then null else old_path end);
end $$;
create function public.nexus_photos(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.nexus_photos(p_action,p_data)$$;
revoke all on function public.nexus_photos(text,jsonb),diz_private.nexus_photos(text,jsonb) from public,anon,authenticated;
grant execute on function public.nexus_photos(text,jsonb),diz_private.nexus_photos(text,jsonb) to authenticated;
