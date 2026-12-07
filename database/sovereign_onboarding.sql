-- Configure initial identity and discovery choices atomically after confirmed email.
create function diz_private.sovereign_onboard(p_data jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
   perform diz_private.ascension_filters('save',f||jsonb_build_object('scope',sc,'base',(f->'base')||jsonb_build_object('min_age',(choice->>'min_age')::int,'max_age',(choice->>'max_age')::int),'extra',(f->'extra')||jsonb_build_object('genders',coalesce(choice->'genders','[]'::jsonb)),'geo',(f->'geo')||coalesce(choice->'geo','{}'::jsonb)));
  end if;
 end loop;
 return jsonb_build_object('ok',true);
end$$;
create function public.sovereign_onboard(p_data jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.sovereign_onboard(p_data)$$;
revoke all on function public.sovereign_onboard(jsonb),diz_private.sovereign_onboard(jsonb) from public,anon,authenticated;
grant execute on function public.sovereign_onboard(jsonb),diz_private.sovereign_onboard(jsonb) to authenticated;
