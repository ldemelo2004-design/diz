
-- Disable new public feed activity; preserve historical records and files.
revoke execute on function public.sovereign_feed(text,jsonb),diz_private.sovereign_feed(text,jsonb),public.sovereign_assets(text,jsonb),diz_private.sovereign_assets(text,jsonb) from public,anon,authenticated;
drop policy if exists sovereign_asset_insert on storage.objects;
create policy diz_no_feed_upload on storage.objects as restrictive for insert to authenticated with check(bucket_id<>'diz-feed-media');
create policy diz_no_feed_update on storage.objects as restrictive for update to authenticated using(bucket_id<>'diz-feed-media') with check(bucket_id<>'diz-feed-media');

create table diz_private.geo_room_messages(
 id bigint generated always as identity primary key,
 room_key text not null, author uuid not null references public.diz_profiles(id) on delete cascade,
 nonce uuid not null, body text not null check(char_length(btrim(body)) between 1 and 500 and octet_length(body)<=2000),
 reply_to bigint references diz_private.geo_room_messages(id) on delete set null,
 created_at timestamptz not null default clock_timestamp(), edited_at timestamptz,
 unique(author,nonce)
);
create index geo_room_recent on diz_private.geo_room_messages(room_key,id desc);
create index geo_room_expiry on diz_private.geo_room_messages(created_at);
create index geo_room_author_recent on diz_private.geo_room_messages(author,created_at desc);
create table diz_private.geo_room_presence(user_id uuid primary key references public.diz_profiles(id) on delete cascade,room_key text not null,expires_at timestamptz not null);
create index geo_room_presence_room on diz_private.geo_room_presence(room_key,expires_at);
create table diz_private.geo_room_rate(user_id uuid primary key references public.diz_profiles(id) on delete cascade,last_sent timestamptz not null,window_start timestamptz not null,used int not null);
alter table diz_private.geo_room_messages enable row level security;
alter table diz_private.geo_room_presence enable row level security;
alter table diz_private.geo_room_rate enable row level security;
revoke all on diz_private.geo_room_messages,diz_private.geo_room_presence,diz_private.geo_room_rate from public,anon,authenticated;

create function diz_private.geo_rooms(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); level text:=p_data->>'level'; cc text:=p_data->>'country'; rg text:=coalesce(p_data->>'region',''); place text:=p_data->>'place_id'; rk text; label text; msg text; mid bigint; ref bigint; n uuid; r diz_private.geo_room_messages; rate diz_private.geo_room_rate; result jsonb; stamp timestamptz:=clock_timestamp(); before_id bigint:=nullif(p_data->>'before','')::bigint;
begin
 if me is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if level='country' and exists(select 1 from diz_private.absolute_places a where a.country=cc) then rg:='';place:=null;label:=cc;
 elsif level='region' and rg<>'' and exists(select 1 from diz_private.absolute_places a where a.country=cc and a.region=rg) then place:=null;label:=rg;
 elsif level='city' then select a.country,a.region,a.city into cc,rg,label from diz_private.absolute_places a where a.id=place; if not found then raise exception 'Invalid city';end if;
 else raise exception 'Invalid room';end if;
 rk:=md5(jsonb_build_array(level,cc,rg,place)::text);
 if p_action='leave' then delete from diz_private.geo_room_presence where user_id=me and room_key=rk;return '{}'::jsonb;end if;
 if p_action='join' then
  insert into diz_private.geo_room_presence values(me,rk,stamp+interval '75 seconds') on conflict(user_id) do update set room_key=excluded.room_key,expires_at=excluded.expires_at;
  return jsonb_build_object('key',rk,'label',label);
 elsif p_action='heartbeat' then
  update diz_private.geo_room_presence set expires_at=stamp+interval '75 seconds' where user_id=me and room_key=rk;return jsonb_build_object('present',found);
 elsif p_action='list' then
  select coalesce(jsonb_agg(to_jsonb(x) order by x.id),'[]'::jsonb) into result from (
   select m.id,m.author,m.body,m.created_at,m.edited_at,m.reply_to,p.display_name,
    case when parent.id is not null and parent.created_at>stamp-interval '24 hours' and diz_private.can_see(parent.author) then left(parent.body,100) else null end reply_body
   from diz_private.geo_room_messages m join public.diz_profiles p on p.id=m.author
   left join diz_private.geo_room_messages parent on parent.id=m.reply_to and parent.room_key=rk
   where m.room_key=rk and m.created_at>stamp-interval '24 hours' and (before_id is null or m.id<before_id) and (m.author=me or diz_private.can_see(m.author))
   order by m.id desc limit 30)x;
  return jsonb_build_object('messages',result,'online',(select count(*) from diz_private.geo_room_presence v where v.room_key=rk and v.expires_at>stamp and (v.user_id=me or diz_private.can_see(v.user_id))));
 elsif p_action='send' then
  msg:=btrim(coalesce(p_data->>'body',''));n:=(p_data->>'nonce')::uuid;ref:=nullif(p_data->>'reply_to','')::bigint;
  if char_length(msg) not between 1 and 500 or octet_length(msg)>2000 or n is null then raise exception 'Invalid message';end if;
  perform pg_advisory_xact_lock(hashtextextended('geo-rate:'||me::text,0));
  select * into r from diz_private.geo_room_messages where author=me and nonce=n;
  if found then if r.room_key<>rk or r.body<>msg then raise exception 'Invalid nonce';end if;return jsonb_build_object('id',r.id);end if;
  if not exists(select 1 from diz_private.geo_room_presence v where v.user_id=me and v.room_key=rk and v.expires_at>stamp) then raise exception 'Join room first';end if;
  select * into rate from diz_private.geo_room_rate where user_id=me;
  if found and (rate.last_sent>stamp-interval '2 seconds' or (rate.window_start>stamp-interval '5 minutes' and rate.used>=60)) then raise exception 'Rate limited';end if;
  if ref is not null and not exists(select 1 from diz_private.geo_room_messages x where x.id=ref and x.room_key=rk and x.created_at>stamp-interval '24 hours' and (x.author=me or diz_private.can_see(x.author))) then raise exception 'Invalid reply';end if;
  perform pg_advisory_xact_lock(hashtextextended('geo-room:'||rk,0));
  if exists(select 1 from diz_private.geo_room_messages where author=me and room_key=rk and body=msg and created_at>stamp-interval '15 seconds') then raise exception 'Duplicate message';end if;
  insert into diz_private.geo_room_rate values(me,stamp,stamp,1) on conflict(user_id) do update set last_sent=stamp,window_start=case when geo_room_rate.window_start<=stamp-interval '5 minutes' then stamp else geo_room_rate.window_start end,used=case when geo_room_rate.window_start<=stamp-interval '5 minutes' then 1 else geo_room_rate.used+1 end;
  insert into diz_private.geo_room_messages(room_key,author,nonce,body,reply_to) values(rk,me,n,msg,ref) returning id into mid;
  delete from diz_private.geo_room_messages where room_key=rk and id in(select x.id from diz_private.geo_room_messages x where x.room_key=rk order by x.id desc offset 300);
  begin perform realtime.send('{}'::jsonb,'changed','diz:room:'||rk,true);exception when others then null;end;
  return jsonb_build_object('id',mid);
 end if;
 mid:=(p_data->>'id')::bigint;
 select * into r from diz_private.geo_room_messages where id=mid and room_key=rk and created_at>stamp-interval '24 hours' and (author=me or diz_private.can_see(author));
 if not found then raise exception 'Message unavailable';end if;
 if p_action='edit' and r.author=me and r.created_at>stamp-interval '10 minutes' then
  msg:=btrim(coalesce(p_data->>'body',''));if char_length(msg) not between 1 and 500 or octet_length(msg)>2000 then raise exception 'Invalid message';end if;
  update diz_private.geo_room_messages set body=msg,edited_at=stamp where id=mid and author=me;
 elsif p_action='delete' and (r.author=me or exists(select 1 from diz_private.apex_admins where user_id=me)) then
  delete from diz_private.geo_room_messages where id=mid;
 elsif p_action='report' and r.author<>me then
  perform pg_advisory_xact_lock(hashtextextended('geo-report:'||me::text,0));
  if (select count(*) from diz_private.reports where reporter=me and created_at>stamp-interval '1 hour')>=10 then raise exception 'Rate limited';end if;
  msg:=btrim(coalesce(p_data->>'reason',''));if char_length(msg) not between 5 and 250 then raise exception 'Invalid reason';end if;
  insert into diz_private.reports(reporter,target,category,detail) values(me,r.author,'outro',left('Sala '||label||' · mensagem #'||mid||' · '||msg||' · Evidência: '||r.body,1000));return '{}'::jsonb;
 else raise exception 'Not authorized' using errcode='42501';end if;
 begin perform realtime.send('{}'::jsonb,'changed','diz:room:'||rk,true);exception when others then null;end;
 return '{}'::jsonb;
end$$;
create function public.geo_rooms(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.geo_rooms(p_action,p_data)$$;
revoke all on function public.geo_rooms(text,jsonb),diz_private.geo_rooms(text,jsonb) from public,anon,authenticated;
grant execute on function public.geo_rooms(text,jsonb),diz_private.geo_rooms(text,jsonb) to authenticated;
create function diz_private.geo_room_channel_allowed(topic text) returns boolean language sql stable security definer set search_path='' as $$select auth.uid() is not null and diz_private.is_onboarded() and exists(select 1 from diz_private.geo_room_presence v where v.user_id=auth.uid() and v.expires_at>now() and topic='diz:room:'||v.room_key)$$;
revoke all on function diz_private.geo_room_channel_allowed(text) from public,anon,authenticated;
grant execute on function diz_private.geo_room_channel_allowed(text) to authenticated;
create policy geo_room_receive on realtime.messages for select to authenticated using(diz_private.geo_room_channel_allowed((select realtime.topic())));
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('diz-geo-room-expiry','*/5 * * * *',$job$delete from diz_private.geo_room_messages where id in(select id from diz_private.geo_room_messages where created_at<now()-interval '24 hours' order by created_at limit 10000);delete from diz_private.geo_room_presence where expires_at<now();delete from diz_private.geo_room_rate where last_sent<now()-interval '1 day';$job$);
