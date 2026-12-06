create or replace function diz_private.nexus_discover(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); f diz_private.discovery_filters; res jsonb; term text; cursor_id uuid;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='save' then
  if coalesce(p_data->>'language','') not in ('','pt','en','es','fr','de','it','ar','hi','ja','ko','zh','ru','tr','id','nl','pl') or coalesce(p_data->>'interest','') not in ('','music','games','sports','movies','art','travel','study','technology','books','food','fitness','photography','nature','fashion') then raise exception 'Invalid filter';end if;
  if (p_data->>'revision')::int=0 then
   insert into diz_private.discovery_filters(user_id,min_age,max_age,gender,language,interest,online_only,revision) values(actor,(p_data->>'min_age')::int,(p_data->>'max_age')::int,p_data->>'gender',coalesce(p_data->>'language',''),coalesce(p_data->>'interest',''),(p_data->>'online_only')::boolean,1) on conflict(user_id) do nothing returning * into f;
  else update diz_private.discovery_filters set min_age=(p_data->>'min_age')::int,max_age=(p_data->>'max_age')::int,gender=p_data->>'gender',language=coalesce(p_data->>'language',''),interest=coalesce(p_data->>'interest',''),online_only=(p_data->>'online_only')::boolean,revision=revision+1 where user_id=actor and revision=(p_data->>'revision')::int returning * into f;end if;
  if not found then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action not in ('get','search','home') or p_action is null then raise exception 'Invalid action';end if;
 select * into f from diz_private.discovery_filters where user_id=actor;
 if f.user_id is null then f.min_age:=18;f.max_age:=90;f.gender:='any';f.language:='';f.interest:='';f.online_only:=false;f.revision:=0;end if;
 if p_action in ('save','get') then return to_jsonb(f)-'user_id';end if;
 term:=left(replace(replace(coalesce(p_data->>'query',''),'%',''),'_',''),60);
 cursor_id:=nullif(p_data->>'cursor','')::uuid;
 select coalesce(jsonb_agg(to_jsonb(rows) order by rows.id),'[]'::jsonb) into res from (
  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  (coalesce(pref.show_online,true) and coalesce(pr.seen_at>clock_timestamp()-interval '75 seconds',false)) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id left join diz_private.preferences pref on pref.user_id=p.id left join diz_private.presence pr on pr.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and (cursor_id is null or p.id>cursor_id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action='home' or diz_private.absolute_geo_match(actor,p.id,'discover'))
  and (p_action='home' or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action='home' or f.online_only) or (coalesce(pref.show_online,true) and coalesce(pr.seen_at>clock_timestamp()-interval '75 seconds',false)))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  order by p.id limit 40
 ) rows;
 return res;
end $$;