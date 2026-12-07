-- PROJECT GOD: presence leases belong to authenticated accounts, never to peers.
create table diz_private.god_presence_leases(
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 client_id uuid not null,
 seen_at timestamptz not null default clock_timestamp(),
 primary key(user_id,client_id)
);
alter table diz_private.god_presence_leases enable row level security;
revoke all on diz_private.god_presence_leases from public,anon,authenticated;
create index god_presence_recent on diz_private.god_presence_leases(seen_at,user_id);
create function diz_private.god_is_online(p_target uuid) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((select show_online from diz_private.preferences where user_id=p_target),true)
 and (exists(select 1 from diz_private.god_presence_leases l where l.user_id=p_target and l.seen_at>statement_timestamp()-interval '75 seconds')
 or exists(select 1 from diz_private.presence p where p.user_id=p_target and p.seen_at>statement_timestamp()-interval '75 seconds'))
$$;
revoke all on function diz_private.god_is_online(uuid) from public,anon,authenticated;
create function diz_private.god_presence(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); client uuid; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='status' then
  if jsonb_typeof(p_data->'ids') is distinct from 'array' or jsonb_array_length(p_data->'ids')>100 then raise exception 'Invalid presence request';end if;
  select coalesce(jsonb_agg(t.id),'[]'::jsonb) into result from (select distinct v::uuid as id from jsonb_array_elements_text(p_data->'ids') v) t
  where (t.id=actor or diz_private.can_see(t.id)) and diz_private.god_is_online(t.id);
  return result;
 end if;
 if p_action not in ('heartbeat','leave') or p_action is null then raise exception 'Invalid action';end if;
 client:=(p_data->>'client_id')::uuid;
 if client is null then raise exception 'Invalid client';end if;
 perform pg_advisory_xact_lock(hashtextextended(actor::text,6714));
 if p_action='leave' then
  delete from diz_private.god_presence_leases where user_id=actor and client_id=client;
  return jsonb_build_object('ok',true);
 end if;
 -- Bounded per-account cleanup; legacy clients keep their existing expiring heartbeat.
 delete from diz_private.god_presence_leases where user_id=actor and seen_at<=clock_timestamp()-interval '75 seconds';
 if not exists(select 1 from diz_private.god_presence_leases where user_id=actor and client_id=client)
 and (select count(*) from diz_private.god_presence_leases where user_id=actor)>=12 then raise exception 'Too many active clients';end if;
 insert into diz_private.god_presence_leases(user_id,client_id) values(actor,client)
 on conflict(user_id,client_id) do update set seen_at=clock_timestamp() where diz_private.god_presence_leases.seen_at<clock_timestamp()-interval '20 seconds';
 return jsonb_build_object('ok',true);
end$$;
create function public.god_presence(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.god_presence(p_action,p_data)$$;
revoke all on function public.god_presence(text,jsonb),diz_private.god_presence(text,jsonb) from public,anon,authenticated;
grant execute on function public.god_presence(text,jsonb),diz_private.god_presence(text,jsonb) to authenticated;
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
 elsif p_action not in ('get','search','home','online') or p_action is null then raise exception 'Invalid action';end if;
 select * into f from diz_private.discovery_filters where user_id=actor;
 if f.user_id is null then f.min_age:=18;f.max_age:=90;f.gender:='any';f.language:='';f.interest:='';f.online_only:=false;f.revision:=0;end if;
 if p_action in ('save','get') then return to_jsonb(f)-'user_id';end if;
 term:=left(replace(replace(coalesce(p_data->>'query',''),'%',''),'_',''),60);
 cursor_id:=nullif(p_data->>'cursor','')::uuid;
 select coalesce(jsonb_agg(to_jsonb(rows) order by rows.id),'[]'::jsonb) into res from (
  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  diz_private.god_is_online(p.id) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and (cursor_id is null or p.id>cursor_id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action in ('home','online') or diz_private.absolute_geo_match(actor,p.id,'discover'))
  and (p_action in ('home','online') or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action in ('home','online') or f.online_only) or diz_private.god_is_online(p.id))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  order by p.id limit 40
 ) rows;
 return res;
end $$;
