CREATE OR REPLACE FUNCTION diz_private.infinity_extra_match(owner_id uuid,target_id uuid,sc text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $function$
select not exists(select 1 from diz_private.infinity_filter_extra f join public.diz_profiles p on p.id=target_id where f.user_id=owner_id and f.scope=sc and not coalesce((coalesce(jsonb_array_length(f.criteria->'genders'),0)=0 or (f.criteria->'genders')?p.gender),false));
$function$;

CREATE OR REPLACE FUNCTION diz_private.nexus_discover(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); f diz_private.discovery_filters; res jsonb; term text; cursor_id uuid; pivot uuid;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='save' then
  if coalesce(p_data->>'language','') not in ('','pt','en','es','fr','de','it','ar','hi','ja','ko','zh','ru','tr','id','nl','pl') or coalesce(p_data->>'interest','') not in ('','music','games','sports','movies','art','travel','study','technology','books','food','fitness','photography','nature','fashion') then raise exception 'Invalid filter';end if;
  if (p_data->>'revision')::int=0 then
   insert into diz_private.discovery_filters(user_id,min_age,max_age,gender,language,interest,online_only,revision) values(actor,(p_data->>'min_age')::int,(p_data->>'max_age')::int,p_data->>'gender','','',(p_data->>'online_only')::boolean,1) on conflict(user_id) do nothing returning * into f;
  else update diz_private.discovery_filters set min_age=(p_data->>'min_age')::int,max_age=(p_data->>'max_age')::int,gender=p_data->>'gender',language='',interest='',online_only=(p_data->>'online_only')::boolean,revision=revision+1 where user_id=actor and revision=(p_data->>'revision')::int returning * into f;end if;
  if not found then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action not in ('get','search','home','online') or p_action is null then raise exception 'Invalid action';end if;
 select * into f from diz_private.discovery_filters where user_id=actor;
 if f.user_id is null then f.min_age:=18;f.max_age:=90;f.gender:='any';f.language:='';f.interest:='';f.online_only:=false;f.revision:=0;end if;
 if p_action in ('save','get') then return (to_jsonb(f)-'user_id')||'{"language":"","interest":""}'::jsonb;end if;
 term:=left(replace(replace(coalesce(p_data->>'query',''),'%',''),'_',''),60);
 cursor_id:=nullif(p_data->>'cursor','')::uuid;
 pivot:=case when p_action='search' and nullif(p_data->>'seed','') is not null then md5(actor::text||left(p_data->>'seed',64))::uuid else '00000000-0000-0000-0000-000000000000'::uuid end;
 select coalesce(jsonb_agg(to_jsonb(rows) order by (rows.id<pivot),rows.id),'[]'::jsonb) into res from (
 select * from ((  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  diz_private.god_is_online(p.id) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action in ('home','online') or (diz_private.absolute_geo_match(actor,p.id,'discover') and diz_private.infinity_extra_match(actor,p.id,'discover')))
  and (p_action in ('home','online') or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender)))
  and (not (p_action in ('home','online') or f.online_only) or diz_private.god_is_online(p.id))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  and p.id>=pivot and (cursor_id is null or (cursor_id>=pivot and p.id>cursor_id))
 order by p.id limit 40) union all (  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  diz_private.god_is_online(p.id) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action in ('home','online') or (diz_private.absolute_geo_match(actor,p.id,'discover') and diz_private.infinity_extra_match(actor,p.id,'discover')))
  and (p_action in ('home','online') or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender)))
  and (not (p_action in ('home','online') or f.online_only) or diz_private.god_is_online(p.id))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  and p.id<pivot and (cursor_id is null or cursor_id>=pivot or p.id>cursor_id)
 order by p.id limit 40)) candidates order by (id<pivot),id limit 40

 ) rows;
 return res;
end $function$
;

CREATE OR REPLACE FUNCTION diz_private.ascension_filters(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); sc text:=p_data->>'scope'; base jsonb; geo jsonb; result jsonb; extra jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if sc is null or sc not in ('discover','text','video') then raise exception 'Invalid scope';end if;
 if p_action='save' then
  base:=p_data->'base';geo:=p_data->'geo';
  if jsonb_typeof(base) is distinct from 'object' or jsonb_typeof(geo) is distinct from 'object' or geo->>'scope' is distinct from sc then raise exception 'Invalid filter';end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||sc,5391));
  if p_data?'extra' then extra:=diz_private.infinity_validate_extra((p_data->'extra')||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb); if sc='discover' then base:=base||'{"gender":"any","language":"","interest":""}'::jsonb;end if;end if;
  if sc='discover' then perform diz_private.nexus_discover('save',base);
  elsif sc='video' then perform diz_private.absolute_video('filter_save',base);
  else perform diz_private.diz_save_filter((base->>'min_age')::int,(base->>'max_age')::int,(base->>'revision')::int);end if;
  -- If either revision fails, both writes roll back.
  perform diz_private.absolute_geo('filter_save',geo);
  if extra is not null then insert into diz_private.infinity_filter_extra(user_id,scope,criteria) values(actor,sc,extra) on conflict(user_id,scope) do update set criteria=excluded.criteria;end if;
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';end if;
 if sc='discover' then base:=diz_private.nexus_discover('get');
 elsif sc='video' then base:=diz_private.absolute_video('filter_get');
 else select jsonb_build_object('min_age',min_age,'max_age',max_age,'revision',revision) into base from public.diz_filters where user_id=actor; base:=coalesce(base,'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 geo:=diz_private.absolute_geo('filter_get',jsonb_build_object('scope',sc));
 select criteria into extra from diz_private.infinity_filter_extra where user_id=actor and scope=sc;
 if extra is null then extra:=jsonb_build_object('genders',case when sc='discover' and coalesce(base->>'gender','any')<>'any' then jsonb_build_array(base->>'gender') else '[]'::jsonb end,'languages',case when sc='discover' and coalesce(base->>'language','')<>'' then jsonb_build_array(base->>'language') else '[]'::jsonb end,'interests',case when sc='discover' and coalesce(base->>'interest','')<>'' then jsonb_build_array(base->>'interest') else '[]'::jsonb end,'intention','','language_mode','any','interest_mode','any');end if;
 extra:=extra||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb;return jsonb_build_object('base',base,'geo',geo,'extra',extra);
end$function$
;

CREATE OR REPLACE FUNCTION diz_private.absolute_geo(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); loc diz_private.absolute_locations; f diz_private.absolute_geo_filters; place diz_private.absolute_places; sc text; cc text; rg text; pid text; radius int; term text; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 cc:=coalesce(p_data->>'country','');rg:=coalesce(p_data->>'region','');pid:=nullif(p_data->>'place_id','');
 if p_action='countries' then select coalesce(jsonb_agg(country order by country),'[]'::jsonb) into result from (select distinct country from diz_private.absolute_places)x;return result;end if;
 if p_action='regions' then select coalesce(jsonb_agg(region order by region),'[]'::jsonb) into result from (select distinct region from diz_private.absolute_places where country=cc and region<>'')x;return result;end if;
 if p_action='cities' then
  if cc='' then return '[]'::jsonb;end if;
  term:=left(replace(replace(coalesce(p_data->>'query',''),'%',''),'_',''),100);
  select coalesce(jsonb_agg(to_jsonb(x) order by x.city,x.region,x.id),'[]'::jsonb) into result from (select id,country,region,city from diz_private.absolute_places where country=cc and (rg='' or region=rg) and (term='' or search_name like '%'||term||'%') order by city,region,id limit 60)x;return result;
 end if;
 if p_action='place_get' then select * into place from diz_private.absolute_places where id=pid;return case when place.id is null then 'null'::jsonb else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null and place.lon is not null) end;end if;
 if p_action='profile_public' then
  if not diz_private.can_see((p_data->>'target_id')::uuid) then raise exception 'Not authorized' using errcode='42501';end if;
  select p.* into place from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=(p_data->>'target_id')::uuid and l.visible;
  return case when place.id is null then 'null'::jsonb else jsonb_build_object('country',place.country,'region',place.region,'city',place.city) end;
 end if;
 if p_action='profile_get' then
  select * into loc from diz_private.absolute_locations where user_id=actor;
  select * into place from diz_private.absolute_places where id=loc.place_id;
  return jsonb_build_object('place',case when place.id is null then null else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null and place.lon is not null) end,'visible',coalesce(loc.visible,false),'revision',coalesce(loc.revision,0));
 elsif p_action='profile_save' then
  if jsonb_typeof(p_data->'visible') is distinct from 'boolean' or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid) then raise exception 'Invalid location';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_locations(user_id,place_id,visible) values(actor,pid,(p_data->>'visible')::boolean and pid is not null) on conflict do nothing returning * into loc;
  else update diz_private.absolute_locations set place_id=pid,visible=(p_data->>'visible')::boolean and pid is not null,revision=revision+1 where user_id=actor and revision=(p_data->>'revision')::int returning * into loc;end if;
  if loc.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
  return diz_private.absolute_geo('profile_get');
 end if;
 sc:=p_data->>'scope';if sc is null or sc not in ('discover','text','video') then raise exception 'Invalid scope';end if;
 if p_action='filter_save' then
  radius:=nullif(p_data->>'radius_km','')::int;
  if radius is not null then cc:='';rg:='';pid:=null;end if;
  if cc<>'' and not exists(select 1 from diz_private.absolute_places where country=cc) or rg<>'' and (cc='' or not exists(select 1 from diz_private.absolute_places where country=cc and region=rg)) or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid and country=cc and (rg='' or region=rg)) then raise exception 'Invalid location';end if;
  if radius is not null and not exists(select 1 from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=actor and p.lat is not null and p.lon is not null) then raise exception 'Choose a supported profile city first';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_geo_filters(user_id,scope,country,region,place_id,radius_km) values(actor,sc,cc,rg,pid,radius) on conflict do nothing returning * into f;
  else update diz_private.absolute_geo_filters set country=cc,region=rg,place_id=pid,radius_km=radius,revision=revision+1 where user_id=actor and scope=sc and revision=(p_data->>'revision')::int returning * into f;end if;
  if f.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action is distinct from 'filter_get' then raise exception 'Invalid action';end if;
 select * into f from diz_private.absolute_geo_filters where user_id=actor and scope=sc;
 return case when f.user_id is null then jsonb_build_object('scope',sc,'country','','region','','place_id',null,'radius_km',null,'revision',0) else to_jsonb(f)-'user_id' end;
end$function$
;

CREATE OR REPLACE FUNCTION diz_private.absolute_geo_match(p_actor uuid, p_target uuid, p_scope text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f diz_private.absolute_geo_filters; target diz_private.absolute_places; origin diz_private.absolute_places;
begin
 select * into f from diz_private.absolute_geo_filters where user_id=p_actor and scope=p_scope;
 if f.user_id is null or (f.country='' and f.region='' and f.place_id is null and f.radius_km is null) then return true;end if;
 select p.* into target from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_target and l.visible;
 if target.id is null then return false;end if;
 if f.radius_km is null and ((f.country<>'' and target.country<>f.country) or (f.region<>'' and target.region<>f.region) or (f.place_id is not null and target.id<>f.place_id)) then return false;end if;
 if f.radius_km is not null then
  select p.* into origin from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_actor;
  if origin.lat is null or origin.lon is null or target.lat is null or target.lon is null then return false;end if;
  if 6371*2*asin(sqrt(least(1.0,greatest(0.0,power(sin(radians(target.lat-origin.lat)/2),2)+cos(radians(origin.lat))*cos(radians(target.lat))*power(sin(radians(target.lon-origin.lon)/2),2)))))>f.radius_km then return false;end if;
 end if;
 return true;
end$function$
;

update diz_private.discovery_filters set language='',interest='',revision=revision+1 where language<>'' or interest<>'';
update diz_private.infinity_filter_extra set criteria=criteria||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb where criteria is distinct from criteria||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb;
update diz_private.absolute_geo_filters set country='',region='',place_id=null,revision=revision+1 where radius_km is not null and (country<>'' or region<>'' or place_id is not null);
update diz_private.absolute_geo_filters f set radius_km=null,revision=revision+1 where radius_km is not null and not exists(select 1 from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=f.user_id and p.lat is not null and p.lon is not null);
CREATE OR REPLACE FUNCTION diz_private.clear_invalid_radius() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $function$
begin
 if tg_op='DELETE' then update diz_private.absolute_geo_filters set radius_km=null,revision=revision+1 where user_id=old.user_id and radius_km is not null;return old;end if;
 if not exists(select 1 from diz_private.absolute_places p where p.id=new.place_id and p.lat is not null and p.lon is not null) then update diz_private.absolute_geo_filters set radius_km=null,revision=revision+1 where user_id=new.user_id and radius_km is not null;end if;return new;
end$function$;
revoke all on function diz_private.clear_invalid_radius() from public,anon,authenticated;
drop trigger if exists clear_invalid_radius on diz_private.absolute_locations;
create trigger clear_invalid_radius after insert or update or delete on diz_private.absolute_locations for each row execute function diz_private.clear_invalid_radius();
CREATE OR REPLACE FUNCTION public.diz_account_owned_objects(p_user uuid) RETURNS table(bucket_id text,name text) LANGUAGE sql SECURITY INVOKER SET search_path TO '' AS $function$
 select o.bucket_id,o.name from storage.objects o where (o.owner_id=p_user::text or o.owner=p_user) order by o.bucket_id,o.name limit 500
$function$;
revoke all on function public.diz_account_owned_objects(uuid) from public,anon,authenticated;
grant execute on function public.diz_account_owned_objects(uuid) to service_role;
