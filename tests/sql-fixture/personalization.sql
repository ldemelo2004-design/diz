-- Synthetic isolated accounts only, after historical regression.
insert into auth.users(id,email_confirmed_at) values('10000000-0000-4000-8000-000000000091',now()),('10000000-0000-4000-8000-000000000092',now());
do $test$
declare a uuid:='10000000-0000-4000-8000-000000000091';b uuid:='10000000-0000-4000-8000-000000000092';bundle jsonb;initial jsonb;place jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.sovereign_onboard('{"name":"New A","username":"personalization_a","birth":"1999-01-01","place_id":"ibge:3537305","location_visible":true,"personal":{"gender":"man","interests":["music"],"languages":["pt"]},"discover":{"min_age":18,"max_age":29,"genders":["woman"],"online_only":true,"geo":{"location_mode":"profile","profile_level":"city"}},"live":{"min_age":18,"max_age":35,"genders":[],"geo":{"location_mode":"any"}}}');
 initial:=public.ascension_filters('initial','{"scope":"discover"}');
 if initial->'geo'->>'location_mode' is distinct from 'profile' or initial->'base'->>'max_age' is distinct from '29' or initial->'extra'->'genders' is distinct from '["woman"]'::jsonb or initial->'base'->>'online_only' is distinct from 'true' then raise exception 'Initial choices lost';end if;
 if public.ascension_filters('get','{"scope":"live"}')->'base'->>'max_age' is distinct from '35' then raise exception 'Live defaults not independent';end if;
 place:=public.personalization_nearest('nearest','{"lat":-21.42,"lon":-50.08}');
 if place->>'id' is distinct from 'ibge:3537305' then raise exception 'Incorrect nearest catalog place';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.sovereign_onboard('{"name":"New B","username":"personalization_b","birth":"1999-01-01","place_id":"ibge:3537305","location_visible":true}');
 if not diz_private.absolute_geo_match(a,b,'discover') then raise exception 'Profile-linked city did not match';end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.absolute_geo('profile_save','{"place_id":"ibge:3550308","visible":true,"revision":1}');
 if diz_private.absolute_geo_match(a,b,'discover') then raise exception 'Linked city did not update';end if;
 bundle:=public.ascension_filters('get','{"scope":"discover"}');
 bundle:=public.ascension_filters('save',bundle||jsonb_build_object('scope','discover','geo',(bundle->'geo')||'{"location_mode":"current","country":"Brasil","region":"São Paulo","place_id":"ibge:3537305","radius_km":null}'::jsonb));
 if not diz_private.absolute_geo_match(a,b,'discover') then raise exception 'Current search city did not match';end if;
 if public.absolute_geo('profile_get')->'place'->>'id' is distinct from 'ibge:3550308' then raise exception 'Search changed profile';end if;
 perform public.absolute_geo('profile_save','{"place_id":"fixture:neighbor","visible":true,"revision":2}');
 if not diz_private.absolute_geo_match(a,b,'discover') then raise exception 'Current search changed with profile';end if;
 if initial is distinct from public.ascension_filters('initial','{"scope":"discover"}') then raise exception 'Snapshot was overwritten';end if;
 if public.ascension_filters('get','{"scope":"live"}')->'base'->>'max_age' is distinct from '35' then raise exception 'Discovery changed live';end if;
 if has_function_privilege('anon','public.personalization_nearest(text,jsonb)','execute') then raise exception 'Anonymous catalog location lookup allowed';end if;
end$test$;
