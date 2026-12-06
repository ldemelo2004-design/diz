-- Independent video queue and relay-only signaling; text API remains compatible.
alter table diz_private.live_queue add column mode text not null default 'text' check(mode in ('text','video'));
alter table diz_private.live_sessions add column mode text not null default 'text' check(mode in ('text','video'));
create table diz_private.absolute_video_filters(user_id uuid primary key references public.diz_profiles(id) on delete cascade,min_age int not null check(min_age between 18 and 90),max_age int not null check(max_age between min_age and 90),revision int not null default 1);
create table diz_private.absolute_video_signals(session_id uuid not null references diz_private.live_sessions(id) on delete cascade,author uuid not null references public.diz_profiles(id) on delete cascade,description jsonb not null,created_at timestamptz not null default now(),primary key(session_id,author));
alter table diz_private.absolute_video_filters enable row level security;
alter table diz_private.absolute_video_signals enable row level security;
revoke all on diz_private.absolute_video_filters,diz_private.absolute_video_signals from public,anon,authenticated;
create function diz_private.absolute_live_core(p_mode text,p_action text,p_session uuid,p_body text,p_nonce uuid)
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
revoke all on function diz_private.absolute_live_core(text,text,uuid,text,uuid) from public,anon,authenticated;
create or replace function diz_private.diz_live(p_action text,p_session uuid default null,p_body text default null,p_nonce uuid default null) returns jsonb language sql security definer set search_path='' as $$select diz_private.absolute_live_core('text',p_action,p_session,p_body,p_nonce)$$;
create function diz_private.absolute_video(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sid uuid; s diz_private.live_sessions; d jsonb; f diz_private.absolute_video_filters; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='filter_get' then select * into f from diz_private.absolute_video_filters where user_id=actor;return case when f.user_id is null then '{"min_age":18,"max_age":90,"revision":0}'::jsonb else to_jsonb(f)-'user_id' end;end if;
 if p_action='filter_save' then
  if (p_data->>'revision')::int=0 then insert into diz_private.absolute_video_filters(user_id,min_age,max_age) values(actor,(p_data->>'min_age')::int,(p_data->>'max_age')::int) on conflict do nothing returning * into f;
  else update diz_private.absolute_video_filters set min_age=(p_data->>'min_age')::int,max_age=(p_data->>'max_age')::int,revision=revision+1 where user_id=actor and revision=(p_data->>'revision')::int returning * into f;end if;
  if f.user_id is null then raise exception 'Revision conflict' using errcode='40001';end if;return to_jsonb(f)-'user_id';
 end if;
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
create function public.absolute_video(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.absolute_video(p_action,p_data)$$;
revoke all on function public.absolute_video(text,jsonb),diz_private.absolute_video(text,jsonb) from public,anon,authenticated;
grant execute on function public.absolute_video(text,jsonb),diz_private.absolute_video(text,jsonb) to authenticated;
create function diz_private.absolute_signal_cleanup() returns trigger language plpgsql security definer set search_path='' as $$begin if new.status in ('ended','continued') then delete from diz_private.absolute_video_signals where session_id=new.id;end if;return new;end$$;
revoke all on function diz_private.absolute_signal_cleanup() from public,anon,authenticated;
create trigger absolute_signal_cleanup after update of status on diz_private.live_sessions for each row execute function diz_private.absolute_signal_cleanup();
