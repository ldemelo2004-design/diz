-- Location catalog: published city data only; never stores precise user coordinates.
create table diz_private.absolute_places(
 id text primary key, country text not null, region text not null, city text not null, search_name text not null,
 lat double precision, lon double precision, source text not null check(source in ('IBGE-derived','GeoNames')),
 check((lat is null)=(lon is null)),check(lat between -90 and 90),check(lon between -180 and 180));
create index absolute_places_country_region on diz_private.absolute_places(country,region,search_name);
create table diz_private.absolute_locations(user_id uuid primary key references public.diz_profiles(id) on delete cascade,place_id text references diz_private.absolute_places(id),visible boolean not null default false,revision int not null default 1);
create table diz_private.absolute_geo_filters(user_id uuid not null references public.diz_profiles(id) on delete cascade,scope text not null check(scope in ('discover','text','video')),country text not null default '',region text not null default '',place_id text references diz_private.absolute_places(id),radius_km int check(radius_km in (10,25,50,100,250,500)),revision int not null default 1,primary key(user_id,scope));
alter table diz_private.absolute_places enable row level security;
alter table diz_private.absolute_locations enable row level security;
alter table diz_private.absolute_geo_filters enable row level security;
revoke all on diz_private.absolute_places,diz_private.absolute_locations,diz_private.absolute_geo_filters from public,anon,authenticated;
create function diz_private.absolute_geo_match(p_actor uuid,p_target uuid,p_scope text) returns boolean language plpgsql stable security definer set search_path='' as $$
declare f diz_private.absolute_geo_filters; target diz_private.absolute_places; origin diz_private.absolute_places;
begin
 select * into f from diz_private.absolute_geo_filters where user_id=p_actor and scope=p_scope;
 if f.user_id is null or (f.country='' and f.region='' and f.place_id is null and f.radius_km is null) then return true;end if;
 select p.* into target from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_target and l.visible;
 if target.id is null then return false;end if;
 if f.country<>'' and target.country<>f.country or f.region<>'' and target.region<>f.region or f.place_id is not null and target.id<>f.place_id then return false;end if;
 if f.radius_km is not null then
  select p.* into origin from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=p_actor;
  if origin.lat is null or target.lat is null then return false;end if;
  if 6371*2*asin(sqrt(least(1.0,greatest(0.0,power(sin(radians(target.lat-origin.lat)/2),2)+cos(radians(origin.lat))*cos(radians(target.lat))*power(sin(radians(target.lon-origin.lon)/2),2)))))>f.radius_km then return false;end if;
 end if;
 return true;
end$$;
revoke all on function diz_private.absolute_geo_match(uuid,uuid,text) from public,anon,authenticated;
create function diz_private.absolute_geo(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if p_action='profile_get' then
  select * into loc from diz_private.absolute_locations where user_id=actor;
  select * into place from diz_private.absolute_places where id=loc.place_id;
  return jsonb_build_object('place',case when place.id is null then null else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null) end,'visible',coalesce(loc.visible,false),'revision',coalesce(loc.revision,0));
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
  if cc<>'' and not exists(select 1 from diz_private.absolute_places where country=cc) or rg<>'' and (cc='' or not exists(select 1 from diz_private.absolute_places where country=cc and region=rg)) or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid and country=cc and (rg='' or region=rg)) then raise exception 'Invalid location';end if;
  if radius is not null and not exists(select 1 from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=actor and p.lat is not null) then raise exception 'Choose a supported profile city first';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_geo_filters(user_id,scope,country,region,place_id,radius_km) values(actor,sc,cc,rg,pid,radius) on conflict do nothing returning * into f;
  else update diz_private.absolute_geo_filters set country=cc,region=rg,place_id=pid,radius_km=radius,revision=revision+1 where user_id=actor and scope=sc and revision=(p_data->>'revision')::int returning * into f;end if;
  if f.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action is distinct from 'filter_get' then raise exception 'Invalid action';end if;
 select * into f from diz_private.absolute_geo_filters where user_id=actor and scope=sc;
 return case when f.user_id is null then jsonb_build_object('scope',sc,'country','','region','','place_id',null,'radius_km',null,'revision',0) else to_jsonb(f)-'user_id' end;
end$$;
create function public.absolute_geo(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.absolute_geo(p_action,p_data)$$;
revoke all on function public.absolute_geo(text,jsonb),diz_private.absolute_geo(text,jsonb) from public,anon,authenticated;
grant execute on function public.absolute_geo(text,jsonb),diz_private.absolute_geo(text,jsonb) to authenticated;
