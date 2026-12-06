-- Durable inbox notifications and own social lists. No message bodies in notifications.
alter table diz_private.notifications drop constraint notifications_kind_check;
alter table diz_private.notifications add constraint notifications_kind_check check(kind in ('follow','request','accepted','message','continuation','support'));
create function diz_private.absolute_notify_message() returns trigger language plpgsql security definer set search_path='' as $$
declare recipient_id uuid;
begin
 select case when a=new.author then b else a end into recipient_id from diz_private.conversations where id=new.conversation_id and new.author in(a,b);
 if recipient_id is not null and not diz_private.blocked(new.author,recipient_id) and not exists(select 1 from diz_private.apex_thread_preferences where conversation_id=new.conversation_id and user_id=recipient_id and muted) then
  insert into diz_private.notifications(recipient,actor,kind,subject) values(recipient_id,new.author,'message',new.conversation_id)
  on conflict(recipient,actor,kind,subject) do update set read_at=null,created_at=clock_timestamp();
 end if;return new;
end$$;
revoke all on function diz_private.absolute_notify_message() from public,anon,authenticated;
create trigger absolute_notify_message after insert on diz_private.messages for each row execute function diz_private.absolute_notify_message();
create function diz_private.absolute_clear_read_notification() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update diz_private.notifications set read_at=coalesce(read_at,clock_timestamp()) where recipient=new.user_id and subject=new.conversation_id and kind='message';
 return new;
end$$;
revoke all on function diz_private.absolute_clear_read_notification() from public,anon,authenticated;
create trigger absolute_clear_read_notification after insert or update on diz_private.read_cursors for each row execute function diz_private.absolute_clear_read_notification();
create function diz_private.absolute_notify_continuation() returns trigger language plpgsql security definer set search_path='' as $$
begin if new.status='continued' and old.status is distinct from 'continued' and new.conversation_id is not null then
 insert into diz_private.notifications(recipient,actor,kind,subject) values(new.a,new.b,'continuation',new.conversation_id),(new.b,new.a,'continuation',new.conversation_id) on conflict do nothing;
 end if;return new;end$$;
revoke all on function diz_private.absolute_notify_continuation() from public,anon,authenticated;
create trigger absolute_notify_continuation after update of status on diz_private.live_sessions for each row execute function diz_private.absolute_notify_continuation();
create or replace function diz_private.nexus_social(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid(); target_id uuid; request_id uuid; conv_id uuid; req diz_private.requests; follows_out boolean; follows_in boolean; result jsonb; open_contact boolean;
begin
 if actor_id is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='connections' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.display_name),'[]'::jsonb) into result from (select p.id,p.display_name,p.username,p.avatar_url,exists(select 1 from diz_private.follows f2 where f2.actor=actor_id and f2.target=p.id) as following,exists(select 1 from diz_private.follows f3 where f3.actor=p.id and f3.target=actor_id) as follows_you from public.diz_profiles p where p.id<>actor_id and diz_private.can_see(p.id) and ((p_data->>'direction'='followers' and exists(select 1 from diz_private.follows f where f.actor=p.id and f.target=actor_id)) or (p_data->>'direction'='following' and exists(select 1 from diz_private.follows f where f.actor=actor_id and f.target=p.id))) order by p.display_name,p.id limit 100)r;return result;
 elsif p_action='counts' then
  return jsonb_build_object('followers',(select count(*) from diz_private.follows f where f.target=actor_id and diz_private.can_see(f.actor)),'following',(select count(*) from diz_private.follows f where f.actor=actor_id and diz_private.can_see(f.target)),'unread',(select count(*) from diz_private.notifications n where n.recipient=actor_id and n.read_at is null and diz_private.can_see(n.actor)));
 elsif p_action='requests' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.updated_at desc),'[]'::jsonb) into result from (
   select q.id,q.sender,q.recipient,q.updated_at,p.display_name,p.username,(q.recipient=actor_id) as incoming from diz_private.requests q join public.diz_profiles p on p.id=case when q.sender=actor_id then q.recipient else q.sender end
   where actor_id in(q.sender,q.recipient) and q.status='pending' and not diz_private.blocked(q.sender,q.recipient) and diz_private.can_see(p.id) order by q.updated_at desc limit 100
  )r;return result;
 elsif p_action='notifications' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (
   select n.id,n.kind,n.created_at,n.read_at,p.display_name,p.username from diz_private.notifications n join public.diz_profiles p on p.id=n.actor
   where n.recipient=actor_id and not diz_private.blocked(actor_id,n.actor) and diz_private.can_see(p.id) order by n.created_at desc limit 100
  )r;return result;
 elsif p_action='read_notifications' then
  update diz_private.notifications set read_at=now() where recipient=actor_id and read_at is null;return jsonb_build_object('ok',true);
 elsif p_action='blocked' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.display_name),'[]'::jsonb) into result from (
   select p.id,p.display_name,p.username from diz_private.blocks b join public.diz_profiles p on p.id=b.target where b.actor=actor_id order by p.display_name limit 100
  )r;return result;
 end if;
 perform pg_advisory_xact_lock(730186);
 if p_action in ('accept','decline','cancel') then
  request_id:=(p_data->>'request_id')::uuid;
  select * into req from diz_private.requests where id=request_id and status='pending' and ((p_action='cancel' and sender=actor_id) or (p_action in ('accept','decline') and recipient=actor_id));
  if req.id is null or diz_private.blocked(req.sender,req.recipient) then raise exception 'Not authorized' using errcode='42501';end if;
  if p_action='accept' then
   if not diz_private.can_see(req.sender) then raise exception 'Not authorized' using errcode='42501';end if;
   insert into diz_private.conversations(a,b) values(least(req.sender,req.recipient),greatest(req.sender,req.recipient)) on conflict(a,b) do update set a=excluded.a returning id into conv_id;
   update diz_private.requests set status='accepted',updated_at=now() where (sender=req.sender and recipient=req.recipient) or (sender=req.recipient and recipient=req.sender);
   insert into diz_private.notifications(recipient,actor,kind,subject) values(req.sender,actor_id,'accepted',req.id) on conflict do nothing;
  else update diz_private.requests set status=case when p_action='cancel' then 'cancelled' else 'declined' end,updated_at=now() where id=req.id;end if;
  return jsonb_build_object('ok',true,'conversation_id',conv_id);
 end if;
 target_id:=(p_data->>'target_id')::uuid;
 if target_id is null or target_id=actor_id then raise exception 'Invalid target';end if;
 if p_action='unblock' then delete from diz_private.blocks where actor=actor_id and target=target_id;return jsonb_build_object('ok',true);end if;
 if not diz_private.can_see(target_id) then raise exception 'Not authorized' using errcode='42501';end if;
 select exists(select 1 from diz_private.follows where actor=actor_id and target=target_id),exists(select 1 from diz_private.follows where actor=target_id and target=actor_id) into follows_out,follows_in;
 select id into conv_id from diz_private.conversations where a=least(actor_id,target_id) and b=greatest(actor_id,target_id);
 select coalesce((select allow_unknown from diz_private.preferences where user_id=target_id),false) into open_contact;
 if p_action='follow' then
  if not follows_out then
   if (select count(*) from diz_private.follows where actor=actor_id and created_at>clock_timestamp()-interval '1 hour')>=40 then raise exception 'Rate limited';end if;
   insert into diz_private.follows(actor,target) values(actor_id,target_id);
   insert into diz_private.notifications(recipient,actor,kind,subject) values(target_id,actor_id,'follow',actor_id) on conflict do nothing;
  end if;follows_out:=true;
 elsif p_action='unfollow' then delete from diz_private.follows where actor=actor_id and target=target_id;follows_out:=false;
 elsif p_action='contact' then
  if conv_id is null then
   if open_contact or (follows_out and follows_in) then
    insert into diz_private.conversations(a,b) values(least(actor_id,target_id),greatest(actor_id,target_id)) on conflict(a,b) do update set a=excluded.a returning id into conv_id;
    update diz_private.requests set status='accepted',updated_at=now() where (sender=actor_id and recipient=target_id) or (sender=target_id and recipient=actor_id);
   else
    select * into req from diz_private.requests where sender=actor_id and recipient=target_id;
    if req.id is not null and req.status='pending' then return jsonb_build_object('request_pending',true);end if;
    if req.id is not null and req.updated_at>clock_timestamp()-interval '24 hours' then raise exception 'Request cooldown';end if;
    if (select count(*) from diz_private.requests where sender=actor_id and updated_at>clock_timestamp()-interval '1 hour')>=15 then raise exception 'Rate limited';end if;
    insert into diz_private.requests(sender,recipient) values(actor_id,target_id) on conflict(sender,recipient) do update set status='pending',updated_at=now() returning id into request_id;
    insert into diz_private.notifications(recipient,actor,kind,subject) values(target_id,actor_id,'request',request_id) on conflict(recipient,actor,kind,subject) do update set read_at=null,created_at=now();
    return jsonb_build_object('request_pending',true);
   end if;
  end if;
 elsif p_action is distinct from 'status' then raise exception 'Invalid action';end if;
 return jsonb_build_object('following',follows_out,'follows_you',follows_in,'friends',follows_out and follows_in,'conversation_id',conv_id,'can_contact',open_contact or (follows_out and follows_in) or conv_id is not null,'request_pending',exists(select 1 from diz_private.requests where sender=actor_id and recipient=target_id and status='pending'));
end $$;
