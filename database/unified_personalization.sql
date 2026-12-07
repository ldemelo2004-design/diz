-- DIZ: preserve existing filters, add explicit location modes and immutable initial preferences.
alter table diz_private.absolute_geo_filters add column location_mode text not null default 'manual' check(location_mode in ('any','profile','manual','current')),add column profile_level text not null default 'city' check(profile_level in ('country','region','city')),add column origin_place_id text references diz_private.absolute_places(id);
update diz_private.absolute_geo_filters set location_mode=case when radius_km is not null then 'profile' when country='' and region='' and place_id is null then 'any' else 'manual' end;
create table diz_private.personalization_initial(user_id uuid not null references public.diz_profiles(id) on delete cascade,scope text not null check(scope in ('discover','text')),snapshot jsonb not null,primary key(user_id,scope));
alter table diz_private.personalization_initial enable row level security;
revoke all on diz_private.personalization_initial from public,anon,authenticated;
CREATE OR REPLACE FUNCTION diz_private.absolute_geo(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); loc diz_private.absolute_locations; f diz_private.absolute_geo_filters; place diz_private.absolute_places; sc text; cc text; rg text; pid text; radius int; term text; result jsonb; mode text; lvl text; origin_id text;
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
 sc:=p_data->>'scope';if sc is null or sc not in ('discover','text','video','live') then raise exception 'Invalid scope';end if;if sc in ('video','live') then sc:='text';end if;
 if p_action='filter_save' then
  radius:=nullif(p_data->>'radius_km','')::int;
  mode:=coalesce(p_data->>'location_mode',case when radius is not null then 'profile' when cc='' and rg='' and pid is null then 'any' else 'manual' end);lvl:=coalesce(p_data->>'profile_level','city');origin_id:=nullif(p_data->>'origin_place_id','');
  if mode not in ('any','profile','manual','current') or lvl not in ('country','region','city') then raise exception 'Invalid location mode';end if;
  if mode='any' then cc:='';rg:='';pid:=null;radius:=null;origin_id:=null; elsif mode='profile' then cc:='';rg:='';pid:=null;origin_id:=null;if not exists(select 1 from diz_private.absolute_locations where user_id=actor and place_id is not null) then raise exception 'Choose a profile city first';end if; elsif mode='current' and pid is null and radius is null then raise exception 'Choose a detected city first';end if;
  if radius is not null then if mode in ('manual','current') then origin_id:=coalesce(origin_id,pid);end if;cc:='';rg:='';pid:=null;else origin_id:=null;end if;
  if cc<>'' and not exists(select 1 from diz_private.absolute_places where country=cc) or rg<>'' and (cc='' or not exists(select 1 from diz_private.absolute_places where country=cc and region=rg)) or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid and country=cc and (rg='' or region=rg)) then raise exception 'Invalid location';end if;
  if radius is not null and not exists(select 1 from diz_private.absolute_places p where p.id=case when mode='profile' then (select l.place_id from diz_private.absolute_locations l where l.user_id=actor) else origin_id end and p.lat is not null and p.lon is not null) then raise exception 'Choose a supported origin city first';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_geo_filters(user_id,scope,country,region,place_id,radius_km,location_mode,profile_level,origin_place_id) values(actor,sc,cc,rg,pid,radius,mode,lvl,origin_id) on conflict do nothing returning * into f;
  else update diz_private.absolute_geo_filters set country=cc,region=rg,place_id=pid,radius_km=radius,location_mode=mode,profile_level=lvl,origin_place_id=origin_id,revision=revision+1 where user_id=actor and scope=sc and revision=(p_data->>'revision')::int returning * into f;end if;
  if f.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action is distinct from 'filter_get' then raise exception 'Invalid action';end if;
 select * into f from diz_private.absolute_geo_filters where user_id=actor and scope=sc;
 return case when f.user_id is null then jsonb_build_object('scope',sc,'country','','region','','place_id',null,'radius_km',null,'location_mode','any','profile_level','city','origin_place_id',null,'revision',0) else to_jsonb(f)-'user_id' end;
end$function$;
CREATE OR REPLACE FUNCTION diz_private.absolute_geo_match(p_actor uuid, p_target uuid, p_scope text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f diz_private.absolute_geo_filters; target diz_private.absolute_places; origin diz_private.absolute_places;
begin
 select * into f from diz_private.absolute_geo_filters where user_id=p_actor and scope=case when p_scope in ('video','live') then 'text' else p_scope end;
 if f.user_id is null or f.location_mode='any' then return true;end if;
 if f.location_mode='profile' then select p.* into origin from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_actor; if origin.id is null then return false;end if; if f.radius_km is null then f.country:=origin.country;f.region:=case when f.profile_level in ('region','city') then origin.region else '' end;f.place_id:=case when f.profile_level='city' then origin.id else null end;end if;end if;
 if f.country='' and f.region='' and f.place_id is null and f.radius_km is null then return true;end if;
 select p.* into target from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_target and l.visible;
 if target.id is null then return false;end if;
 if f.radius_km is null and ((f.country<>'' and target.country<>f.country) or (f.region<>'' and target.region<>f.region) or (f.place_id is not null and target.id<>f.place_id)) then return false;end if;
 if f.radius_km is not null then
  if f.location_mode<>'profile' then select p.* into origin from diz_private.absolute_places p where p.id=f.origin_place_id;end if;
  if origin.lat is null or origin.lon is null or target.lat is null or target.lon is null then return false;end if;
  if 6371*2*asin(sqrt(least(1.0,greatest(0.0,power(sin(radians(target.lat-origin.lat)/2),2)+cos(radians(origin.lat))*cos(radians(target.lat))*power(sin(radians(target.lon-origin.lon)/2),2)))))>f.radius_km then return false;end if;
 end if;
 return true;
end$function$;
CREATE OR REPLACE FUNCTION diz_private.ascension_filters(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); sc text:=p_data->>'scope'; base jsonb; geo jsonb; result jsonb; extra jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if sc is null or sc not in ('discover','text','video','live') then raise exception 'Invalid scope';end if;
 if sc in ('video','live') then sc:='text';end if;
 if p_action='initial' then select snapshot into result from diz_private.personalization_initial where user_id=actor and scope=sc;return coalesce(result,'null'::jsonb);end if;
 if p_action='save' then
  base:=p_data->'base';geo:=p_data->'geo';
  if jsonb_typeof(base) is distinct from 'object' or jsonb_typeof(geo) is distinct from 'object' or (case when geo->>'scope' in ('live','video') then 'text' else geo->>'scope' end) is distinct from sc then raise exception 'Invalid filter';end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||sc,5391));
  if p_data?'extra' then extra:=diz_private.infinity_validate_extra((p_data->'extra')||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb); if sc='discover' then base:=base||'{"gender":"any","language":"","interest":""}'::jsonb;end if;end if;
  if sc='discover' then perform diz_private.nexus_discover('save',base);
  else perform diz_private.diz_save_filter((base->>'min_age')::int,(base->>'max_age')::int,(base->>'revision')::int);end if;
  -- If either revision fails, both writes roll back.
  perform diz_private.absolute_geo('filter_save',geo||jsonb_build_object('scope',sc));
  if extra is not null then insert into diz_private.infinity_filter_extra(user_id,scope,criteria) values(actor,sc,extra) on conflict(user_id,scope) do update set criteria=excluded.criteria;end if;
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';end if;
 if sc='discover' then base:=diz_private.nexus_discover('get');
 else select jsonb_build_object('min_age',min_age,'max_age',max_age,'revision',revision) into base from public.diz_filters where user_id=actor; base:=coalesce(base,'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 geo:=diz_private.absolute_geo('filter_get',jsonb_build_object('scope',sc));
 select criteria into extra from diz_private.infinity_filter_extra where user_id=actor and scope=sc;
 if extra is null then extra:=jsonb_build_object('genders',case when sc='discover' and coalesce(base->>'gender','any')<>'any' then jsonb_build_array(base->>'gender') else '[]'::jsonb end,'languages',case when sc='discover' and coalesce(base->>'language','')<>'' then jsonb_build_array(base->>'language') else '[]'::jsonb end,'interests',case when sc='discover' and coalesce(base->>'interest','')<>'' then jsonb_build_array(base->>'interest') else '[]'::jsonb end,'intention','','language_mode','any','interest_mode','any');end if;
 extra:=extra||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb;return jsonb_build_object('base',base,'geo',geo,'extra',extra);
end$function$;
CREATE OR REPLACE FUNCTION diz_private.sovereign_onboard(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); u text:=lower(btrim(p_data->>'username')); pf jsonb; f jsonb; pref jsonb; sc text; choice jsonb; loc text;
begin
 if actor is null then raise exception 'Not authorized' using errcode='42501';end if;
 if u is null or u !~ '^[a-z0-9_]+$' or octet_length(u)>256 or u in ('admin','diz','support','moderator') then raise exception 'Invalid username';end if;
 perform diz_private.diz_create_profile(p_data->>'name',u,(p_data->>'birth')::date);
 pf:=diz_private.nexus_profile('get')->'profile';
 if p_data?'personal' then
  pref:=p_data->'personal';
  perform diz_private.nexus_profile('save',pf||jsonb_build_object('bio',coalesce(pref->>'bio',''),'gender',coalesce(pref->>'gender','unspecified'),'languages',coalesce(pref->'languages','[]'::jsonb),'interests',coalesce(pref->'interests','[]'::jsonb),'intention',coalesce(pref->>'intention','conversation')));
 end if;
 if p_data?'privacy' then
  pref:=p_data->'privacy';perform diz_private.nexus_profile('privacy',jsonb_build_object('revision',0,'show_online',coalesce((pref->>'show_online')::boolean,true),'allow_unknown',coalesce((pref->>'allow_unknown')::boolean,false)));
 end if;
 loc:=nullif(p_data->>'place_id','');
 if loc is not null then perform diz_private.absolute_geo('profile_save',jsonb_build_object('place_id',loc,'visible',coalesce((p_data->>'location_visible')::boolean,false),'revision',0));end if;
 foreach sc in array array['discover','live'] loop
  choice:=p_data->sc;
  if choice is not null and jsonb_typeof(choice)='object' then
   f:=diz_private.ascension_filters('get',jsonb_build_object('scope',sc));
   perform diz_private.ascension_filters('save',f||jsonb_build_object('scope',sc,'base',(f->'base')||jsonb_build_object('min_age',(choice->>'min_age')::int,'max_age',(choice->>'max_age')::int,'online_only',coalesce((choice->>'online_only')::boolean,false)),'extra',(f->'extra')||jsonb_build_object('genders',coalesce(choice->'genders','[]'::jsonb)),'geo',(f->'geo')||coalesce(choice->'geo','{}'::jsonb)));
  end if;
  insert into diz_private.personalization_initial(user_id,scope,snapshot) values(actor,case when sc='live' then 'text' else sc end,diz_private.ascension_filters('get',jsonb_build_object('scope',sc))) on conflict do nothing;
 end loop;
 return jsonb_build_object('ok',true);
end$function$;
-- Only approximate coordinates submitted by an authenticated confirmed account.
-- The nearest catalog center is a suggestion, never a definitive municipal boundary.
create function diz_private.personalization_nearest(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare a double precision:=(p_data->>'lat')::double precision; b double precision:=(p_data->>'lon')::double precision; result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action<>'nearest' or a is null or b is null or not(a between -90 and 90 and b between -180 and 180) then raise exception 'Invalid location';end if;
 a:=round(a::numeric,2)::double precision;b:=round(b::numeric,2)::double precision;
 select jsonb_build_object('id',x.id,'country',x.country,'region',x.region,'city',x.city,'has_distance',true,'distance_km',round(x.km::numeric)) into result from
 (select p.id,p.country,p.region,p.city,6371*2*asin(sqrt(least(1.0,greatest(0.0,power(sin(radians(p.lat-a)/2),2)+cos(radians(a))*cos(radians(p.lat))*power(sin(radians(p.lon-b)/2),2))))) km from diz_private.absolute_places p where p.lat is not null and p.lon is not null and p.lat between a-0.5 and a+0.5)x
 where x.km<=35 order by x.km,x.id limit 1;
 return coalesce(result,'null'::jsonb);
end$$;
create function public.personalization_nearest(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.personalization_nearest(p_action,p_data)$$;
revoke all on function public.personalization_nearest(text,jsonb),diz_private.personalization_nearest(text,jsonb) from public,anon,authenticated;
grant execute on function public.personalization_nearest(text,jsonb),diz_private.personalization_nearest(text,jsonb) to authenticated;
