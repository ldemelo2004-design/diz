create or replace function diz_private.ascension_catalog(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cc text:=coalesce(p_data->>'country','');rg text:=coalesce(p_data->>'region','');term text;cursor_place diz_private.absolute_places;cursor_id text:=nullif(p_data->>'cursor',''); result jsonb;
begin
 if auth.uid() is null or not exists(select 1 from auth.users where id=auth.uid() and email_confirmed_at is not null) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='countries' then return (select coalesce(jsonb_agg(x.country order by x.country),'[]'::jsonb) from (select distinct country from diz_private.absolute_places)x);end if;
 if p_action='regions' then return (select coalesce(jsonb_agg(x.region order by x.region),'[]'::jsonb) from (select distinct region from diz_private.absolute_places where country=cc)x);end if;
 if p_action='place_get' then return (select jsonb_build_object('id',id,'country',country,'region',region,'city',city,'has_distance',lat is not null) from diz_private.absolute_places where id=p_data->>'place_id');end if;
 if p_action<>'cities' or cc='' then raise exception 'Invalid catalog query';end if;
 term:=left(translate(lower(coalesce(p_data->>'query','')),'áàâãäéèêëíìîïóòôõöúùûüçñýÿ','aaaaaeeeeiiiiooooouuuucnyy'),100);
 if cursor_id is not null then
  select * into cursor_place from diz_private.absolute_places where id=cursor_id and country=cc and (rg='' or region=rg) and strpos(search_name,term)>0;
  if cursor_place.id is null then raise exception 'Invalid catalog cursor';end if;
 end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.city,x.region,x.id),'[]'::jsonb) into result from
 (select id,country,region,city,(lat is not null) as has_distance from diz_private.absolute_places where country=cc and (rg='' or region=rg) and strpos(search_name,term)>0 and (cursor_id is null or (city,region,id)>(cursor_place.city,cursor_place.region,cursor_place.id)) order by city,region,id limit 51)x;
 return jsonb_build_object('items',case when jsonb_array_length(result)>50 then result-50 else result end,'next',case when jsonb_array_length(result)>50 then result->49->>'id' else null end);
end$$;
