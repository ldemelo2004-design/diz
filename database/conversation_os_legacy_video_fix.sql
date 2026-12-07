create or replace function diz_private.absolute_video(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sid uuid; s diz_private.live_sessions; d jsonb; f diz_private.absolute_video_filters; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='filter_get' then return coalesce((select to_jsonb(age_pref)-'user_id' from public.diz_filters age_pref where age_pref.user_id=actor),'{"min_age":18,"max_age":90,"revision":0}'::jsonb);end if;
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

