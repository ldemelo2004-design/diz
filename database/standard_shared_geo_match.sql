CREATE OR REPLACE FUNCTION diz_private.absolute_geo_match(p_actor uuid, p_target uuid, p_scope text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare f diz_private.absolute_geo_filters; target diz_private.absolute_places; origin diz_private.absolute_places;
begin
 select * into f from diz_private.absolute_geo_filters where user_id=p_actor and scope=case when p_scope in ('video','live') then 'text' else p_scope end;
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

