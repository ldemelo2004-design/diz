create or replace function diz_private.absolute_geo(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if p_action='place_get' then select * into place from diz_private.absolute_places where id=pid;return case when place.id is null then 'null'::jsonb else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null) end;end if;
 if p_action='profile_public' then
  if not diz_private.can_see((p_data->>'target_id')::uuid) then raise exception 'Not authorized' using errcode='42501';end if;
  select p.* into place from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=(p_data->>'target_id')::uuid and l.visible;
  return case when place.id is null then 'null'::jsonb else jsonb_build_object('country',place.country,'region',place.region,'city',place.city) end;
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
  from diz_private.diz_profiles p join diz_private.birthdates b on b.user_id=p.id left join diz_private.preferences pref on pref.user_id=p.id left join diz_private.presence pr on pr.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and (cursor_id is null or p.id>cursor_id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action='home' or diz_private.absolute_geo_match(actor,p.id,'discover'))
  and (p_action='home' or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action='home' or f.online_only) or (coalesce(pref.show_online,true) and coalesce(pr.seen_at>clock_timestamp()-interval '75 seconds',false)))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  order by p.id limit 40
 ) rows;
 return res;
end $$;

create or replace function diz_private.absolute_live_core(p_mode text,p_action text,p_session uuid,p_body text,p_nonce uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); s diz_private.live_sessions; mine diz_private.live_queue; candidate uuid; other uuid; conv uuid; out_messages jsonb; partner jsonb; t timestamptz;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_mode is null or p_mode not in ('text','video') or p_action is null or p_action not in ('start','poll','ready','send','continue','end','skip','cancel') then raise exception 'Invalid action'; end if;
 perform pg_advisory_xact_lock(730186); t:=clock_timestamp();
 delete from diz_private.live_queue where touched_at<t-interval '20 seconds';
 update diz_private.live_sessions set status='ended',closed_at=t where
 (status='reserved' and created_at<t-case when mode='video' then interval '55 seconds' else interval '20 seconds' end) or (status='active' and ends_at<=t);
 if exists(select 1 from diz_private.live_sessions where actor in(a,b) and status in ('reserved','active') and mode<>p_mode) or exists(select 1 from diz_private.live_queue where user_id=actor and mode<>p_mode) then
 if p_action='poll' then return jsonb_build_object('state','idle','server_now',t); end if;
 raise exception 'Another live mode is active' using errcode='55000';
 end if;
 select * into s from diz_private.live_sessions where mode=p_mode and (a=actor or b=actor) and status in ('reserved','active') order by created_at desc limit 1;
 if p_action in ('ready','send','continue','end','skip') and (s.id is null or p_session is distinct from s.id) then
  if p_session is not null then select * into s from diz_private.live_sessions where id=p_session and mode=p_mode and (a=actor or b=actor); end if;
  if s.id is null then return jsonb_build_object('state','idle','server_now',t); end if;
  if s.status in ('reserved','active') then raise exception 'Session conflict'; end if;
  return jsonb_build_object('state',s.status,'id',s.id,'conversation_id',s.conversation_id,'server_now',t);
 end if;
 if p_action='cancel' then
  delete from diz_private.live_queue where user_id=actor and mode=p_mode;
  if s.id is not null then update diz_private.live_sessions set status='ended',closed_at=t where id=s.id returning * into s; end if;
  return jsonb_build_object('state','idle','server_now',t);
 end if;
 if s.id is not null then
  other:=case when s.a=actor then s.b else s.a end;
  if not diz_private.can_see(other) or not exists(select 1 from diz_private.birthdates where user_id=other and date_part('year',age(current_date,birth_date)) between 18 and 90) then
   update diz_private.live_sessions set status='ended',closed_at=t where id=s.id returning * into s;
  elsif p_action='ready' and s.status='reserved' then
   update diz_private.live_sessions set a_ready=a_ready or a=actor,b_ready=b_ready or b=actor where id=s.id returning * into s;
   if s.a_ready and s.b_ready then update diz_private.live_sessions set status='active',started_at=t,ends_at=t+interval '300 seconds' where id=s.id returning * into s; end if;
  elsif p_action='send' then
   if s.status<>'active' or s.ends_at<=t or p_nonce is null or p_body is null or char_length(btrim(p_body)) not between 1 and 2000 then raise exception 'Invalid message'; end if;
   if (select count(*) from diz_private.live_messages where author=actor and created_at>t-interval '10 seconds')>=15 then raise exception 'Rate limited'; end if;
   insert into diz_private.live_messages(session_id,author,nonce,body) values(s.id,actor,p_nonce,btrim(p_body)) on conflict(author,nonce) do nothing;
  elsif p_action='continue' then
   if s.status<>'active' or s.ends_at<=t then raise exception 'Expired'; end if;
   update diz_private.live_sessions set a_vote=a_vote or a=actor,b_vote=b_vote or b=actor where id=s.id returning * into s;
   if s.a_vote and s.b_vote then
    insert into diz_private.conversations(a,b) values(s.a,s.b) on conflict(a,b) do update set a=excluded.a returning id into conv;
    update diz_private.live_sessions set status='continued',conversation_id=conv,closed_at=t where id=s.id returning * into s;
   end if;
  elsif p_action in ('end','skip') then
   update diz_private.live_sessions set status='ended',closed_at=t where id=s.id returning * into s;
   if p_action='skip' then s:=null; p_action:='start'; end if;
  end if;
 end if;
 if s.id is null and p_action in ('start','poll') then
  if p_action='start' then
   insert into diz_private.live_queue(user_id,min_age,max_age,mode) select actor,coalesce(case when p_mode='video' then v.min_age else f.min_age end,18),coalesce(case when p_mode='video' then v.max_age else f.max_age end,90),p_mode from (select 1) x left join public.diz_filters f on f.user_id=actor left join diz_private.absolute_video_filters v on v.user_id=actor on conflict(user_id) do nothing;
  end if;
  update diz_private.live_queue set touched_at=t where user_id=actor and mode=p_mode returning * into mine;
  if mine.user_id is not null then
   select q.user_id into candidate from diz_private.live_queue q
   join diz_private.birthdates ob on ob.user_id=q.user_id
   join diz_private.birthdates mb on mb.user_id=actor
   where q.mode=p_mode and q.user_id<>actor and q.touched_at>=t-interval '20 seconds'
   and date_part('year',age(current_date,ob.birth_date)) between mine.min_age and mine.max_age
   and date_part('year',age(current_date,mb.birth_date)) between q.min_age and q.max_age
   and diz_private.can_see(q.user_id)
   and diz_private.absolute_geo_match(actor,q.user_id,p_mode) and diz_private.absolute_geo_match(q.user_id,actor,p_mode)
   and not (exists(select 1 from diz_private.follows fo where fo.actor=mine.user_id and fo.target=q.user_id) and exists(select 1 from diz_private.follows fi where fi.actor=q.user_id and fi.target=mine.user_id))
   and not exists(select 1 from diz_private.conversations c where c.a=least(actor,q.user_id) and c.b=greatest(actor,q.user_id))
   and not exists(select 1 from diz_private.live_sessions l where l.a=least(actor,q.user_id) and l.b=greatest(actor,q.user_id) and l.created_at>t-interval '5 minutes')
   and not exists(select 1 from diz_private.live_sessions l where (l.a=q.user_id or l.b=q.user_id) and l.status in ('reserved','active'))
   order by q.entered_at,q.user_id limit 1;
   if candidate is not null then
    delete from diz_private.live_queue where user_id in(actor,candidate);
    insert into diz_private.live_sessions(a,b,mode) values(least(actor,candidate),greatest(actor,candidate),p_mode) returning * into s;
   else return jsonb_build_object('state','queued','server_now',t); end if;
  end if;
 end if;
 if s.id is null and p_action='poll' and p_session is not null then select * into s from diz_private.live_sessions where id=p_session and mode=p_mode and (a=actor or b=actor); end if;
 if s.id is null then
  if p_action='poll' and p_session is null then select * into s from diz_private.live_sessions where mode=p_mode and (a=actor or b=actor) and status='ended' and closed_at>t-interval '25 seconds' order by created_at desc limit 1; end if;
  if s.id is null then return jsonb_build_object('state','idle','server_now',t); end if;
 end if;
 if s.status in ('ended','continued') then return jsonb_build_object('state',s.status,'id',s.id,'conversation_id',s.conversation_id,'server_now',t); end if;
 other:=case when s.a=actor then s.b else s.a end;
 select jsonb_build_object('id',p.id,'display_name',p.display_name,'username',p.username,'age',date_part('year',age(current_date,b.birth_date))) into partner from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id where p.id=other;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.seq),'[]'::jsonb) into out_messages from (select seq,author,body,created_at from diz_private.live_messages where session_id=s.id order by seq desc limit 100) m;
 return jsonb_build_object('state',s.status,'id',s.id,'partner',partner,'initiator',actor=s.a,'own_vote',case when actor=s.a then s.a_vote else s.b_vote end,'own_ready',case when actor=s.a then s.a_ready else s.b_ready end,'ends_at',s.ends_at,'server_now',t,'messages',out_messages);
end $$;