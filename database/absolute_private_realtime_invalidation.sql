-- Private invalidation channel only. No messages, SDP, IDs of peers or other personal data in payloads.
create policy absolute_private_invalidation on realtime.messages for select to authenticated using((select realtime.topic())='diz:user:'||(select auth.uid())::text and (select diz_private.is_onboarded()));
create function diz_private.absolute_invalidate(p_user uuid,p_event text) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_user is not null and p_event in ('inbox','live','social') then perform realtime.send('{}'::jsonb,p_event,'diz:user:'||p_user::text,true);end if;
exception when others then null; -- durable mutations remain successful; clients recover using authorized polling.
end$$;
revoke all on function diz_private.absolute_invalidate(uuid,text) from public,anon,authenticated;
create function diz_private.absolute_message_event() returns trigger language plpgsql security definer set search_path='' as $$
declare c diz_private.conversations;
begin
 select * into c from diz_private.conversations where id=new.conversation_id;
 perform diz_private.absolute_invalidate(c.a,'inbox');perform diz_private.absolute_invalidate(c.b,'inbox');return new;
end$$;
revoke all on function diz_private.absolute_message_event() from public,anon,authenticated;
create trigger absolute_message_event after insert or update on diz_private.messages for each row execute function diz_private.absolute_message_event();
create function diz_private.absolute_live_event() returns trigger language plpgsql security definer set search_path='' as $$
declare s diz_private.live_sessions;
begin
 if tg_table_name='live_sessions' then
  if tg_op='UPDATE' and new.status is not distinct from old.status and new.a_ready is not distinct from old.a_ready and new.b_ready is not distinct from old.b_ready then return new;end if;
  s:=new;
 else select * into s from diz_private.live_sessions where id=new.session_id;end if;
 perform diz_private.absolute_invalidate(s.a,'live');perform diz_private.absolute_invalidate(s.b,'live');return new;
end$$;
revoke all on function diz_private.absolute_live_event() from public,anon,authenticated;
create trigger absolute_live_session_event after insert or update on diz_private.live_sessions for each row execute function diz_private.absolute_live_event();
create trigger absolute_live_message_event after insert on diz_private.live_messages for each row execute function diz_private.absolute_live_event();
create trigger absolute_live_signal_event after insert on diz_private.absolute_video_signals for each row execute function diz_private.absolute_live_event();
create function diz_private.absolute_notification_event() returns trigger language plpgsql security definer set search_path='' as $$
begin if tg_op='INSERT' or new.read_at is distinct from old.read_at or new.created_at is distinct from old.created_at then perform diz_private.absolute_invalidate(new.recipient,'social');end if;return new;end$$;
revoke all on function diz_private.absolute_notification_event() from public,anon,authenticated;
create trigger absolute_notification_event after insert or update on diz_private.notifications for each row execute function diz_private.absolute_notification_event();
