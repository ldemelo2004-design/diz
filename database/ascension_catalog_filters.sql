-- ASCENSION: geographic picker pagination and transactional filter writes.
create function diz_private.ascension_catalog(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare cc text:=coalesce(p_data->>'country','');rg text:=coalesce(p_data->>'region','');term text;cursor_place diz_private.absolute_places;cursor_id text:=nullif(p_data->>'cursor',''); result jsonb;
begin
 if auth.uid() is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action in ('countries','regions','place_get') then return diz_private.absolute_geo(p_action,p_data);end if;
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
create function public.ascension_catalog(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.ascension_catalog(p_action,p_data)$$;
revoke all on function public.ascension_catalog(text,jsonb),diz_private.ascension_catalog(text,jsonb) from public,anon,authenticated;
grant execute on function public.ascension_catalog(text,jsonb),diz_private.ascension_catalog(text,jsonb) to authenticated;
create function diz_private.ascension_filters(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sc text:=p_data->>'scope'; base jsonb; geo jsonb; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if sc is null or sc not in ('discover','text','video') then raise exception 'Invalid scope';end if;
 if p_action='save' then
  base:=p_data->'base';geo:=p_data->'geo';
  if jsonb_typeof(base) is distinct from 'object' or jsonb_typeof(geo) is distinct from 'object' or geo->>'scope' is distinct from sc then raise exception 'Invalid filter';end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||sc,5391));
  if sc='discover' then perform diz_private.nexus_discover('save',base);
  elsif sc='video' then perform diz_private.absolute_video('filter_save',base);
  else perform diz_private.diz_save_filter((base->>'min_age')::int,(base->>'max_age')::int,(base->>'revision')::int);end if;
  -- If either revision fails, both writes roll back.
  perform diz_private.absolute_geo('filter_save',geo);
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';end if;
 if sc='discover' then base:=diz_private.nexus_discover('get');
 elsif sc='video' then base:=diz_private.absolute_video('filter_get');
 else select jsonb_build_object('min_age',min_age,'max_age',max_age,'revision',revision) into base from public.diz_filters where user_id=actor; base:=coalesce(base,'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 geo:=diz_private.absolute_geo('filter_get',jsonb_build_object('scope',sc));
 return jsonb_build_object('base',base,'geo',geo);
end$$;
create function public.ascension_filters(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.ascension_filters(p_action,p_data)$$;
revoke all on function public.ascension_filters(text,jsonb),diz_private.ascension_filters(text,jsonb) from public,anon,authenticated;
grant execute on function public.ascension_filters(text,jsonb),diz_private.ascension_filters(text,jsonb) to authenticated;
