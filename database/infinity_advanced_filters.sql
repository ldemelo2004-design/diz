-- Additional explicit criteria. Empty arrays mean unrestricted; each scope is independent.
create table diz_private.infinity_filter_extra(user_id uuid references public.diz_profiles(id) on delete cascade,scope text check(scope in ('discover','text','video')),criteria jsonb not null,primary key(user_id,scope));
alter table diz_private.infinity_filter_extra enable row level security;
revoke all on diz_private.infinity_filter_extra from public,anon,authenticated;
create function diz_private.infinity_validate_extra(v jsonb) returns jsonb language plpgsql immutable set search_path='' as $$
declare g text[];l text[];i text[];lm text;im text;intent text;
begin
 if jsonb_typeof(v) is distinct from 'object' or jsonb_typeof(v->'genders') is distinct from 'array' or jsonb_typeof(v->'languages') is distinct from 'array' or jsonb_typeof(v->'interests') is distinct from 'array' then raise exception 'Invalid extra filters';end if;
 if jsonb_array_length(v->'genders')>5 or jsonb_array_length(v->'languages')>16 or jsonb_array_length(v->'interests')>15 then raise exception 'Too many criteria';end if;
 select coalesce(array_agg(distinct x),'{}') into g from jsonb_array_elements_text(v->'genders') x;
 select coalesce(array_agg(distinct x),'{}') into l from jsonb_array_elements_text(v->'languages') x;
 select coalesce(array_agg(distinct x),'{}') into i from jsonb_array_elements_text(v->'interests') x;
 lm:=v->>'language_mode';im:=v->>'interest_mode';intent:=coalesce(v->>'intention','');
 if array_position(g,null) is not null or array_position(l,null) is not null or array_position(i,null) is not null or not g<@array['unspecified','woman','man','nonbinary','other'] or not l<@array['pt','en','es','fr','de','it','ar','hi','ja','ko','zh','ru','tr','id','nl','pl'] or not i<@array['music','games','sports','movies','art','travel','study','technology','books','food','fitness','photography','nature','fashion'] or lm is null or lm not in ('any','all') or im is null or im not in ('any','all') or intent not in ('','conversation','friendship','languages','culture') then raise exception 'Invalid filter values';end if;
 return jsonb_build_object('genders',g,'languages',l,'interests',i,'intention',intent,'language_mode',lm,'interest_mode',im);
end$$;
create function diz_private.infinity_extra_match(owner_id uuid,target_id uuid,sc text) returns boolean language sql stable security definer set search_path='' as $$
 select not exists(select 1 from diz_private.infinity_filter_extra f join public.diz_profiles p on p.id=target_id where f.user_id=owner_id and f.scope=sc and not (
 (jsonb_array_length(f.criteria->'genders')=0 or (f.criteria->'genders')?p.gender)
 and (jsonb_array_length(f.criteria->'languages')=0 or case when f.criteria->>'language_mode'='all' then array(select jsonb_array_elements_text(f.criteria->'languages'))<@p.languages else array(select jsonb_array_elements_text(f.criteria->'languages'))&&p.languages end)
 and (jsonb_array_length(f.criteria->'interests')=0 or case when f.criteria->>'interest_mode'='all' then array(select jsonb_array_elements_text(f.criteria->'interests'))<@p.interests else array(select jsonb_array_elements_text(f.criteria->'interests'))&&p.interests end)
 and (f.criteria->>'intention'='' or p.intention=f.criteria->>'intention')
 ));
$$;
revoke all on function diz_private.infinity_extra_match(uuid,uuid,text),diz_private.infinity_validate_extra(jsonb) from public,anon,authenticated;
create or replace function diz_private.ascension_filters(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sc text:=p_data->>'scope'; base jsonb; geo jsonb; result jsonb; extra jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if sc is null or sc not in ('discover','text','video') then raise exception 'Invalid scope';end if;
 if p_action='save' then
  base:=p_data->'base';geo:=p_data->'geo';
  if jsonb_typeof(base) is distinct from 'object' or jsonb_typeof(geo) is distinct from 'object' or geo->>'scope' is distinct from sc then raise exception 'Invalid filter';end if;
  perform pg_advisory_xact_lock(hashtextextended(actor::text||sc,5391));
  if p_data?'extra' then extra:=diz_private.infinity_validate_extra(p_data->'extra'); if sc='discover' then base:=base||'{"gender":"any","language":"","interest":""}'::jsonb;end if;end if;
  if sc='discover' then perform diz_private.nexus_discover('save',base);
  elsif sc='video' then perform diz_private.absolute_video('filter_save',base);
  else perform diz_private.diz_save_filter((base->>'min_age')::int,(base->>'max_age')::int,(base->>'revision')::int);end if;
  -- If either revision fails, both writes roll back.
  perform diz_private.absolute_geo('filter_save',geo);
  if extra is not null then insert into diz_private.infinity_filter_extra(user_id,scope,criteria) values(actor,sc,extra) on conflict(user_id,scope) do update set criteria=excluded.criteria;end if;
 elsif p_action is distinct from 'get' then raise exception 'Invalid action';end if;
 if sc='discover' then base:=diz_private.nexus_discover('get');
 elsif sc='video' then base:=diz_private.absolute_video('filter_get');
 else select jsonb_build_object('min_age',min_age,'max_age',max_age,'revision',revision) into base from public.diz_filters where user_id=actor; base:=coalesce(base,'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
 geo:=diz_private.absolute_geo('filter_get',jsonb_build_object('scope',sc));
 select criteria into extra from diz_private.infinity_filter_extra where user_id=actor and scope=sc;
 if extra is null then extra:=jsonb_build_object('genders',case when sc='discover' and coalesce(base->>'gender','any')<>'any' then jsonb_build_array(base->>'gender') else '[]'::jsonb end,'languages',case when sc='discover' and coalesce(base->>'language','')<>'' then jsonb_build_array(base->>'language') else '[]'::jsonb end,'interests',case when sc='discover' and coalesce(base->>'interest','')<>'' then jsonb_build_array(base->>'interest') else '[]'::jsonb end,'intention','','language_mode','any','interest_mode','any');end if;
 return jsonb_build_object('base',base,'geo',geo,'extra',extra);
end$$;

create or replace function diz_private.nexus_discover(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); f diz_private.discovery_filters; res jsonb; term text; cursor_id uuid; pivot uuid;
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
 pivot:=case when p_action='search' and p_data?'seed' then md5(actor::text||left(p_data->>'seed',64))::uuid else '00000000-0000-0000-0000-000000000000'::uuid end;
 select coalesce(jsonb_agg(to_jsonb(rows) order by (rows.id<pivot),rows.id),'[]'::jsonb) into res from (
 select * from ((  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  diz_private.god_is_online(p.id) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action in ('home','online') or (diz_private.absolute_geo_match(actor,p.id,'discover') and diz_private.infinity_extra_match(actor,p.id,'discover')))
  and (p_action in ('home','online') or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action in ('home','online') or f.online_only) or diz_private.god_is_online(p.id))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  and p.id>=pivot and (cursor_id is null or (cursor_id>=pivot and p.id>cursor_id))
 order by p.id limit 40) union all (  select p.id,p.username,p.display_name,date_part('year',age(current_date,b.birth_date))::int as age,p.bio,p.avatar_url,p.gender,p.languages,p.interests,p.intention,
  diz_private.god_is_online(p.id) as online
  from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id
  where p.id<>actor and diz_private.can_see(p.id) and date_part('year',age(current_date,b.birth_date)) between 18 and 90
  and (p_action in ('home','online') or (diz_private.absolute_geo_match(actor,p.id,'discover') and diz_private.infinity_extra_match(actor,p.id,'discover')))
  and (p_action in ('home','online') or (date_part('year',age(current_date,b.birth_date)) between f.min_age and f.max_age and (f.gender='any' or p.gender=f.gender) and (f.language='' or f.language=any(p.languages)) and (f.interest='' or f.interest=any(p.interests))))
  and (not (p_action in ('home','online') or f.online_only) or diz_private.god_is_online(p.id))
  and (term='' or p.display_name ilike '%'||term||'%' or p.username ilike '%'||term||'%')
  and p.id<pivot and (cursor_id is null or cursor_id>=pivot or p.id>cursor_id)
 order by p.id limit 40)) candidates order by (id<pivot),id limit 40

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
 select jsonb_build_object('id',p.id,'display_name',p.display_name,'username',p.username,'age',date_part('year',age(current_date,b.birth_date))) into partner from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id where p.id=other;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.seq),'[]'::jsonb) into out_messages from (select seq,author,body,created_at from diz_private.live_messages where session_id=s.id order by seq desc limit 100) m;
 return jsonb_build_object('state',s.status,'id',s.id,'partner',partner,'initiator',actor=s.a,'own_vote',case when actor=s.a then s.a_vote else s.b_vote end,'own_ready',case when actor=s.a then s.a_ready else s.b_ready end,'ends_at',s.ends_at,'server_now',t,'messages',out_messages);
end $$;
