-- STANDARD: one canonical live preference (legacy text storage); old video APIs adapt.
-- Refuse migration if historical configurations conflict. Preserve existing data instead of choosing arbitrarily.
do $$begin
 if exists(select 1 from public.diz_filters t join diz_private.absolute_video_filters v using(user_id) where (t.min_age,t.max_age) is distinct from (v.min_age,v.max_age))
 or exists(select 1 from diz_private.absolute_geo_filters t join diz_private.absolute_geo_filters v using(user_id) where t.scope='text' and v.scope='video' and (t.country,t.region,t.place_id,t.radius_km) is distinct from (v.country,v.region,v.place_id,v.radius_km))
 or exists(select 1 from diz_private.infinity_filter_extra t join diz_private.infinity_filter_extra v using(user_id) where t.scope='text' and v.scope='video' and t.criteria is distinct from v.criteria)
 then raise exception 'Conflicting historical live preferences require reconciliation';end if;
end$$;
insert into public.diz_filters(user_id,min_age,max_age,revision) select user_id,min_age,max_age,revision from diz_private.absolute_video_filters on conflict(user_id) do nothing;
insert into diz_private.absolute_geo_filters(user_id,scope,country,region,place_id,radius_km,revision) select user_id,'text',country,region,place_id,radius_km,revision from diz_private.absolute_geo_filters where scope='video' on conflict(user_id,scope) do nothing;
insert into diz_private.infinity_filter_extra(user_id,scope,criteria) select user_id,'text',criteria from diz_private.infinity_filter_extra where scope='video' on conflict(user_id,scope) do nothing;
-- Retain historical video rows; they are no longer read by the matching engine.
CREATE OR REPLACE FUNCTION diz_private.ascension_filters(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); sc text:=p_data->>'scope'; base jsonb; geo jsonb; result jsonb; extra jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if sc is null or sc not in ('discover','text','video','live') then raise exception 'Invalid scope';end if;
 if sc in ('video','live') then sc:='text';end if;
 if p_action='save' then
  base:=p_data->'base';geo:=p_data->'geo';
  if jsonb_typeof(base) is distinct from 'object' or jsonb_typeof(geo) is distinct from 'object' or (case when geo->>'scope' in ('live','video') then 'text' else geo->>'scope' end) is distinct from sc then raise exception 'Invalid filter';end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||sc,5391));
  if p_data?'extra' then extra:=diz_private.infinity_validate_extra((p_data->'extra')||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb); if sc='discover' then base:=base||'{"gender":"any","language":"","interest":""}'::jsonb;end if;end if;
  if sc='discover' then perform diz_private.nexus_discover('save',base);
  else perform diz_private.diz_save_filter((base->>'min_age')::int,(base->>'max_age')::int,(base->>'revision')::int);end if;
  -- If either revision fails, both writes roll back.
  perform diz_private.absolute_geo('filter_save',geo||jsonb_build_object('scope',sc));
  if extra is not null then insert into diz_private.infinity_filter_extra(user_id,scope,criteria) values(actor,sc,extra) on conflict(user_id,scope) do update set criteria=excluded.criteria;end if;
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';end if;
 if sc='discover' then base:=diz_private.nexus_discover('get');
 else select jsonb_build_object('min_age',min_age,'max_age',max_age,'revision',revision) into base from public.diz_filters where user_id=actor; base:=coalesce(base,'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 geo:=diz_private.absolute_geo('filter_get',jsonb_build_object('scope',sc));
 select criteria into extra from diz_private.infinity_filter_extra where user_id=actor and scope=sc;
 if extra is null then extra:=jsonb_build_object('genders',case when sc='discover' and coalesce(base->>'gender','any')<>'any' then jsonb_build_array(base->>'gender') else '[]'::jsonb end,'languages',case when sc='discover' and coalesce(base->>'language','')<>'' then jsonb_build_array(base->>'language') else '[]'::jsonb end,'interests',case when sc='discover' and coalesce(base->>'interest','')<>'' then jsonb_build_array(base->>'interest') else '[]'::jsonb end,'intention','','language_mode','any','interest_mode','any');end if;
 extra:=extra||'{"languages":[],"interests":[],"intention":"","language_mode":"any","interest_mode":"any"}'::jsonb;return jsonb_build_object('base',base,'geo',geo,'extra',extra);
end$function$
;


CREATE OR REPLACE FUNCTION diz_private.absolute_geo(p_action text, p_data jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if p_action='place_get' then select * into place from diz_private.absolute_places where id=pid;return case when place.id is null then 'null'::jsonb else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null and place.lon is not null) end;end if;
 if p_action='profile_public' then
  if not diz_private.can_see((p_data->>'target_id')::uuid) then raise exception 'Not authorized' using errcode='42501';end if;
  select p.* into place from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=(p_data->>'target_id')::uuid and l.visible;
  return case when place.id is null then 'null'::jsonb else jsonb_build_object('country',place.country,'region',place.region,'city',place.city) end;
 end if;
 if p_action='profile_get' then
  select * into loc from diz_private.absolute_locations where user_id=actor;
  select * into place from diz_private.absolute_places where id=loc.place_id;
  return jsonb_build_object('place',case when place.id is null then null else jsonb_build_object('id',place.id,'country',place.country,'region',place.region,'city',place.city,'has_distance',place.lat is not null and place.lon is not null) end,'visible',coalesce(loc.visible,false),'revision',coalesce(loc.revision,0));
 elsif p_action='profile_save' then
  if jsonb_typeof(p_data->'visible') is distinct from 'boolean' or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid) then raise exception 'Invalid location';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_locations(user_id,place_id,visible) values(actor,pid,(p_data->>'visible')::boolean and pid is not null) on conflict do nothing returning * into loc;
  else update diz_private.absolute_locations set place_id=pid,visible=(p_data->>'visible')::boolean and pid is not null,revision=revision+1 where user_id=actor and revision=(p_data->>'revision')::int returning * into loc;end if;
  if loc.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
  return diz_private.absolute_geo('profile_get');
 end if;
 sc:=p_data->>'scope';if sc is null or sc not in ('discover','text','video','live') then raise exception 'Invalid scope';end if;if sc in ('video','live') then sc:='text';end if;
 if p_action='filter_save' then
  radius:=nullif(p_data->>'radius_km','')::int;
  if radius is not null then cc:='';rg:='';pid:=null;end if;
  if cc<>'' and not exists(select 1 from diz_private.absolute_places where country=cc) or rg<>'' and (cc='' or not exists(select 1 from diz_private.absolute_places where country=cc and region=rg)) or pid is not null and not exists(select 1 from diz_private.absolute_places where id=pid and country=cc and (rg='' or region=rg)) then raise exception 'Invalid location';end if;
  if radius is not null and not exists(select 1 from diz_private.absolute_locations l join diz_private.absolute_places p on p.id=l.place_id where l.user_id=actor and p.lat is not null and p.lon is not null) then raise exception 'Choose a supported profile city first';end if;
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_geo_filters(user_id,scope,country,region,place_id,radius_km) values(actor,sc,cc,rg,pid,radius) on conflict do nothing returning * into f;
  else update diz_private.absolute_geo_filters set country=cc,region=rg,place_id=pid,radius_km=radius,revision=revision+1 where user_id=actor and scope=sc and revision=(p_data->>'revision')::int returning * into f;end if;
  if f.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;
 elsif p_action is distinct from 'filter_get' then raise exception 'Invalid action';end if;
 select * into f from diz_private.absolute_geo_filters where user_id=actor and scope=sc;
 return case when f.user_id is null then jsonb_build_object('scope',sc,'country','','region','','place_id',null,'radius_km',null,'revision',0) else to_jsonb(f)-'user_id' end;
end$function$
;



CREATE OR REPLACE FUNCTION diz_private.infinity_extra_match(owner_id uuid,target_id uuid,sc text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $function$
select not exists(select 1 from diz_private.infinity_filter_extra f join public.diz_profiles p on p.id=target_id where f.user_id=owner_id and f.scope=case when sc in ('video','live') then 'text' else sc end and not coalesce((coalesce(jsonb_array_length(f.criteria->'genders'),0)=0 or (f.criteria->'genders')?p.gender),false));
$function$;


create or replace function diz_private.absolute_video(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sid uuid; s diz_private.live_sessions; d jsonb; f diz_private.absolute_video_filters; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='filter_get' then return coalesce((select to_jsonb(f)-'user_id' from public.diz_filters f where f.user_id=actor),'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 if p_action='filter_save' then return diz_private.diz_save_filter((p_data->>'min_age')::int,(p_data->>'max_age')::int,(p_data->>'revision')::int);end if;
 sid:=nullif(p_data->>'session_id','')::uuid;
 if p_action in ('start','poll','ready','send','continue','end','skip','cancel') then return diz_private.absolute_live_core('video',p_action,sid,p_data->>'body',nullif(p_data->>'nonce','')::uuid);end if;
 if p_action not in ('signal_get','signal_set') then raise exception 'Invalid action';end if;
 perform pg_advisory_xact_lock(730186);
 select * into s from diz_private.live_sessions where id=sid and mode='video' and actor in(a,b) and ((status='reserved' and created_at>clock_timestamp()-interval '55 seconds') or (status='active' and ends_at>clock_timestamp()));
 if s.id is null or not diz_private.can_see(case when actor=s.a then s.b else s.a end) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='signal_set' then
  d:=p_data->'description';
  if jsonb_typeof(d) is distinct from 'object' or d->>'type' is distinct from (case when actor=s.a then 'offer' else 'answer' end) or jsonb_typeof(d->'sdp') is distinct from 'string' or length(d->>'sdp') not between 10 and 32000 then raise exception 'Invalid signal';end if;
  -- Reject host and reflexive ICE candidates, and non-relay SDP candidates.
  if exists(select 1 from regexp_split_to_table(d->>'sdp',E'\\r?\\n') l where l like 'a=candidate:%' and l not like '% typ relay%') then raise exception 'Relay required';end if;
  if not exists(select 1 from regexp_split_to_table(d->>'sdp',E'\\r?\\n') l where l like 'a=candidate:% typ relay%') then raise exception 'Relay required';end if;
  insert into diz_private.absolute_video_signals(session_id,author,description) values(sid,actor,jsonb_build_object('type',d->>'type','sdp',d->>'sdp')) on conflict do nothing;
  return jsonb_build_object('ok',true);
 end if;
 select description into result from diz_private.absolute_video_signals where session_id=sid and author<>actor;
 return coalesce(result,'null'::jsonb);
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
   if p_mode='video' and (select count(*) from diz_private.absolute_video_signals where session_id=s.id)<>2 then raise exception 'Video negotiation incomplete';end if;
   update diz_private.live_sessions set a_ready=a_ready or a=actor,b_ready=b_ready or b=actor where id=s.id returning * into s;
   if s.a_ready and s.b_ready then update diz_private.live_sessions set status='active',started_at=t,ends_at=t+interval '180 seconds' where id=s.id returning * into s; end if;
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
   insert into diz_private.live_queue(user_id,min_age,max_age,mode) select actor,coalesce(f.min_age,18),coalesce(f.max_age,90),p_mode from (select 1) x left join public.diz_filters f on f.user_id=actor on conflict(user_id) do nothing;
  end if;
  -- Re-read authoritative ages even if a preference changes while queued.
  update diz_private.live_queue q set min_age=coalesce((select f.min_age from public.diz_filters f where f.user_id=q.user_id),18),max_age=coalesce((select f.max_age from public.diz_filters f where f.user_id=q.user_id),90) where q.user_id=actor and q.mode=p_mode;
  update diz_private.live_queue set touched_at=t where user_id=actor and mode=p_mode returning * into mine;
  if mine.user_id is not null then
   select q.user_id into candidate from diz_private.live_queue q
   join diz_private.birthdates ob on ob.user_id=q.user_id
   join diz_private.birthdates mb on mb.user_id=actor
   where q.mode=p_mode and q.user_id<>actor and q.touched_at>=t-interval '20 seconds'
   and date_part('year',age(current_date,ob.birth_date)) between mine.min_age and mine.max_age
   and date_part('year',age(current_date,mb.birth_date)) between coalesce((select f.min_age from public.diz_filters f where f.user_id=q.user_id),18) and coalesce((select f.max_age from public.diz_filters f where f.user_id=q.user_id),90)
   and diz_private.can_see(q.user_id)
   and diz_private.absolute_geo_match(actor,q.user_id,p_mode) and diz_private.absolute_geo_match(q.user_id,actor,p_mode)
   and diz_private.infinity_extra_match(actor,q.user_id,p_mode) and diz_private.infinity_extra_match(q.user_id,actor,p_mode)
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
 select jsonb_build_object('id',p.id,'display_name',p.display_name,'username',p.username,'avatar_url',p.avatar_url,'age',date_part('year',age(current_date,b.birth_date))) into partner from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id where p.id=other;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.seq),'[]'::jsonb) into out_messages from (select seq,author,body,created_at from diz_private.live_messages where session_id=s.id order by seq desc limit 100) m;
 return jsonb_build_object('state',s.status,'id',s.id,'partner',partner,'initiator',actor=s.a,'own_vote',case when actor=s.a then s.a_vote else s.b_vote end,'own_ready',case when actor=s.a then s.a_ready else s.b_ready end,'ends_at',s.ends_at,'server_now',t,'messages',out_messages);
end $$;
