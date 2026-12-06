-- NEXUS: account preferences, independent discovery filters, real presence.
alter table public.diz_profiles add column gender text not null default 'unspecified' check(gender in ('unspecified','woman','man','nonbinary','other')),
 add column languages text[] not null default '{}', add column interests text[] not null default '{}',
 add column intention text not null default 'conversation' check(intention in ('conversation','friendship','languages','culture')),
 add column revision integer not null default 1 check(revision>0);
create table diz_private.preferences (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 show_online boolean not null default true, allow_unknown boolean not null default false,
 revision integer not null default 1
);
create table diz_private.presence (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 seen_at timestamptz not null default clock_timestamp()
);
create table diz_private.discovery_filters (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 min_age integer not null check(min_age between 18 and 90), max_age integer not null check(max_age between min_age and 90),
 gender text not null default 'any' check(gender in ('any','woman','man','nonbinary','other')),
 language text not null default '', interest text not null default '', online_only boolean not null default false,
 revision integer not null check(revision>0)
);
alter table diz_private.preferences enable row level security;
alter table diz_private.presence enable row level security;
alter table diz_private.discovery_filters enable row level security;
revoke all on diz_private.preferences,diz_private.presence,diz_private.discovery_filters from public,anon,authenticated;
create function diz_private.nexus_profile(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); p public.diz_profiles; prefs diz_private.preferences; langs text[]; ints text[];
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='save' then
  if jsonb_typeof(p_data->'languages') is distinct from 'array' or jsonb_typeof(p_data->'interests') is distinct from 'array' then raise exception 'Invalid lists';end if;
  select array(select distinct v from jsonb_array_elements_text(p_data->'languages') v order by v) into langs;
  select array(select distinct v from jsonb_array_elements_text(p_data->'interests') v order by v) into ints;
  if cardinality(langs)>8 or not langs <@ array['pt','en','es','fr','de','it','ar','hi','ja','ko','zh','ru','tr','id','nl','pl']::text[] or cardinality(ints)>12 or not ints <@ array['music','games','sports','movies','art','travel','study','technology','books','food','fitness','photography','nature','fashion']::text[] then raise exception 'Invalid lists';end if;
  update public.diz_profiles set display_name=btrim(p_data->>'display_name'),bio=coalesce(p_data->>'bio',''),gender=p_data->>'gender',languages=langs,interests=ints,intention=p_data->>'intention',revision=revision+1
    where id=actor and revision=(p_data->>'revision')::integer returning * into p;
  if not found then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action='privacy' then
  if jsonb_typeof(p_data->'show_online') is distinct from 'boolean' or jsonb_typeof(p_data->'allow_unknown') is distinct from 'boolean' then raise exception 'Invalid privacy';end if;
  insert into diz_private.preferences(user_id,show_online,allow_unknown,revision) values(actor,(p_data->>'show_online')::boolean,(p_data->>'allow_unknown')::boolean,1)
  on conflict(user_id) do update set show_online=excluded.show_online,allow_unknown=excluded.allow_unknown,revision=diz_private.preferences.revision+1
  where diz_private.preferences.revision=(p_data->>'revision')::integer returning * into prefs;
  if not found then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action='heartbeat' then
  insert into diz_private.presence(user_id,seen_at) values(actor,clock_timestamp()) on conflict(user_id) do update set seen_at=excluded.seen_at where diz_private.presence.seen_at<clock_timestamp()-interval '15 seconds';
  return jsonb_build_object('ok',true);
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';
 end if;
 select * into p from public.diz_profiles where id=actor;
 select * into prefs from diz_private.preferences where user_id=actor;
 return jsonb_build_object('profile',to_jsonb(p),'privacy',jsonb_build_object('show_online',coalesce(prefs.show_online,true),'allow_unknown',coalesce(prefs.allow_unknown,false),'revision',coalesce(prefs.revision,0)));
end $$;
create function diz_private.nexus_discover(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
  where p.id<>actor and not diz_private.blocked(actor,p.id) and (cursor_id is null or p.id>cursor_id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action='home' or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action='home' or f.online_only) or (coalesce(pref.show_online,true) and coalesce(pr.seen_at>clock_timestamp()-interval '75 seconds',false)))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  order by p.id limit 40
 ) rows;
 return res;
end $$;
create function public.nexus_profile(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.nexus_profile(p_action,p_data)$$;
create function public.nexus_discover(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.nexus_discover(p_action,p_data)$$;
revoke all on function public.nexus_profile(text,jsonb),public.nexus_discover(text,jsonb),diz_private.nexus_profile(text,jsonb),diz_private.nexus_discover(text,jsonb) from public,anon,authenticated;
grant execute on function public.nexus_profile(text,jsonb),public.nexus_discover(text,jsonb),diz_private.nexus_profile(text,jsonb),diz_private.nexus_discover(text,jsonb) to authenticated;
