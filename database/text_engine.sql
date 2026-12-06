-- Apply only after bootstrap.sql in an isolated DIZ development database.
-- Draft: not executed in this session. All state transitions through checked RPCs.
begin;
create table diz_private.blocks (
 actor uuid not null references public.diz_profiles(id) on delete cascade,
 target uuid not null references public.diz_profiles(id) on delete cascade,
 created_at timestamptz not null default now(), primary key(actor,target), check(actor<>target)
);
create table diz_private.live_queue (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 min_age int not null check(min_age>=18), max_age int not null check(max_age<=90 and max_age>=min_age),
 entered_at timestamptz not null default now(), touched_at timestamptz not null default now()
);
create table diz_private.conversations (
 id uuid primary key default gen_random_uuid(),
 a uuid not null references public.diz_profiles(id) on delete cascade,
 b uuid not null references public.diz_profiles(id) on delete cascade,
 created_at timestamptz not null default now(), unique(a,b), check(a<b)
);
create table diz_private.live_sessions (
 id uuid primary key default gen_random_uuid(),
 a uuid not null references public.diz_profiles(id) on delete cascade,
 b uuid not null references public.diz_profiles(id) on delete cascade,
 status text not null default 'reserved' check(status in ('reserved','active','ended','continued')),
 created_at timestamptz not null default now(), started_at timestamptz, ends_at timestamptz, closed_at timestamptz,
 a_ready boolean not null default false,b_ready boolean not null default false,
 a_vote boolean not null default false,b_vote boolean not null default false,
 conversation_id uuid references diz_private.conversations(id) on delete set null,
 check(a<b)
);
create index diz_live_a on diz_private.live_sessions(a,created_at desc);
create index diz_live_b on diz_private.live_sessions(b,created_at desc);
create table diz_private.live_messages (
 seq bigint generated always as identity primary key,
 session_id uuid not null references diz_private.live_sessions(id) on delete cascade,
 author uuid not null references public.diz_profiles(id) on delete cascade,
 nonce uuid not null, body text not null check(char_length(btrim(body)) between 1 and 2000),
 created_at timestamptz not null default now(),unique(author,nonce)
);
create index diz_live_message_order on diz_private.live_messages(session_id,seq desc);
create table diz_private.messages (
 seq bigint generated always as identity primary key,
 conversation_id uuid not null references diz_private.conversations(id) on delete cascade,
 author uuid not null references public.diz_profiles(id) on delete cascade,
 nonce uuid not null, body text not null check(char_length(btrim(body)) between 1 and 2000),
 created_at timestamptz not null default now(),unique(author,nonce)
);
create index diz_message_order on diz_private.messages(conversation_id,seq desc);
create table diz_private.archives (
 conversation_id uuid not null references diz_private.conversations(id) on delete cascade,
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 primary key(conversation_id,user_id)
);
create table diz_private.reports (
 id uuid primary key default gen_random_uuid(), reporter uuid not null references public.diz_profiles(id) on delete cascade,
 target uuid not null references public.diz_profiles(id) on delete cascade,
 category text not null check(category in ('assédio','spam','menor','outro')),
 detail text not null default '' check(char_length(detail)<=1000),created_at timestamptz not null default now(),check(reporter<>target)
);
alter table diz_private.blocks enable row level security;
alter table diz_private.live_queue enable row level security;
alter table diz_private.conversations enable row level security;
alter table diz_private.live_sessions enable row level security;
alter table diz_private.live_messages enable row level security;
alter table diz_private.messages enable row level security;
alter table diz_private.archives enable row level security;
alter table diz_private.reports enable row level security;
revoke all on all tables in schema diz_private from public,anon,authenticated;
create function diz_private.blocked(p_a uuid,p_b uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from diz_private.blocks where (actor=p_a and target=p_b) or (actor=p_b and target=p_a))
$$;
revoke all on function diz_private.blocked(uuid,uuid) from public,anon,authenticated;
create function diz_private.can_see(p_target uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and diz_private.is_onboarded() and not diz_private.blocked(auth.uid(),p_target)
 and exists(select 1 from diz_private.birthdates where user_id=p_target and date_part('year',age(current_date,birth_date)) between 18 and 90)
$$;
revoke all on function diz_private.can_see(uuid) from public,anon;
grant execute on function diz_private.can_see(uuid) to authenticated;
drop policy diz_profile_select on public.diz_profiles;
create policy diz_profile_select on public.diz_profiles for select to authenticated using(id=(select auth.uid()) or diz_private.can_see(id));
-- A single transaction advisory lock serializes all transitions in the first text engine.
-- Replace with scoped locks only after concurrent-integration tests establish equivalent guarantees.
create function public.diz_live(p_action text,p_session uuid default null,p_body text default null,p_nonce uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); s diz_private.live_sessions; mine diz_private.live_queue; candidate uuid; other uuid; conv uuid; out_messages jsonb; partner jsonb; t timestamptz;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_action is null or p_action not in ('start','poll','ready','send','continue','end','skip','cancel') then raise exception 'Invalid action'; end if;
 perform pg_advisory_xact_lock(730186); t:=clock_timestamp();
 delete from diz_private.live_queue where touched_at<t-interval '20 seconds';
 update diz_private.live_sessions set status='ended',closed_at=t where
 (status='reserved' and created_at<t-interval '20 seconds') or (status='active' and ends_at<=t);
 select * into s from diz_private.live_sessions where (a=actor or b=actor) and status in ('reserved','active') order by created_at desc limit 1;
 if p_action in ('ready','send','continue','end','skip') and (s.id is null or p_session is distinct from s.id) then
  if p_session is not null then select * into s from diz_private.live_sessions where id=p_session and (a=actor or b=actor); end if;
  if s.id is null then return jsonb_build_object('state','idle','server_now',t); end if;
  if s.status in ('reserved','active') then raise exception 'Session conflict'; end if;
  return jsonb_build_object('state',s.status,'id',s.id,'conversation_id',s.conversation_id,'server_now',t);
 end if;
 if p_action='cancel' then
  delete from diz_private.live_queue where user_id=actor;
  if s.id is not null then update diz_private.live_sessions set status='ended',closed_at=t where id=s.id returning * into s; end if;
  return jsonb_build_object('state','idle','server_now',t);
 end if;
 if s.id is not null then
  other:=case when s.a=actor then s.b else s.a end;
  if diz_private.blocked(actor,other) or not exists(select 1 from diz_private.birthdates where user_id=other and date_part('year',age(current_date,birth_date)) between 18 and 90) then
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
   insert into diz_private.live_queue(user_id,min_age,max_age) select actor,coalesce(f.min_age,18),coalesce(f.max_age,90) from (select 1) x left join public.diz_filters f on f.user_id=actor on conflict(user_id) do nothing;
  end if;
  update diz_private.live_queue set touched_at=t where user_id=actor returning * into mine;
  if mine.user_id is not null then
   select q.user_id into candidate from diz_private.live_queue q
   join diz_private.birthdates ob on ob.user_id=q.user_id
   join diz_private.birthdates mb on mb.user_id=actor
   where q.user_id<>actor and q.touched_at>=t-interval '20 seconds'
   and date_part('year',age(current_date,ob.birth_date)) between mine.min_age and mine.max_age
   and date_part('year',age(current_date,mb.birth_date)) between q.min_age and q.max_age
   and not diz_private.blocked(actor,q.user_id)
   and not exists(select 1 from diz_private.conversations c where c.a=least(actor,q.user_id) and c.b=greatest(actor,q.user_id))
   and not exists(select 1 from diz_private.live_sessions l where l.a=least(actor,q.user_id) and l.b=greatest(actor,q.user_id) and l.created_at>t-interval '5 minutes')
   and not exists(select 1 from diz_private.live_sessions l where (l.a=q.user_id or l.b=q.user_id) and l.status in ('reserved','active'))
   order by q.entered_at,q.user_id limit 1;
   if candidate is not null then
    delete from diz_private.live_queue where user_id in(actor,candidate);
    insert into diz_private.live_sessions(a,b) values(least(actor,candidate),greatest(actor,candidate)) returning * into s;
   else return jsonb_build_object('state','queued','server_now',t); end if;
  end if;
 end if;
 if s.id is null and p_action='poll' and p_session is not null then select * into s from diz_private.live_sessions where id=p_session and (a=actor or b=actor); end if;
 if s.id is null then
  if p_action='poll' and p_session is null then select * into s from diz_private.live_sessions where (a=actor or b=actor) and status='ended' and closed_at>t-interval '25 seconds' order by created_at desc limit 1; end if;
  if s.id is null then return jsonb_build_object('state','idle','server_now',t); end if;
 end if;
 if s.status in ('ended','continued') then return jsonb_build_object('state',s.status,'id',s.id,'conversation_id',s.conversation_id,'server_now',t); end if;
 other:=case when s.a=actor then s.b else s.a end;
 select jsonb_build_object('id',p.id,'display_name',p.display_name,'username',p.username,'age',date_part('year',age(current_date,b.birth_date))) into partner from public.diz_profiles p join diz_private.birthdates b on b.user_id=p.id where p.id=other;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.seq),'[]'::jsonb) into out_messages from (select seq,author,body,created_at from diz_private.live_messages where session_id=s.id order by seq desc limit 100) m;
 return jsonb_build_object('state',s.status,'id',s.id,'partner',partner,'own_vote',case when actor=s.a then s.a_vote else s.b_vote end,'own_ready',case when actor=s.a then s.a_ready else s.b_ready end,'ends_at',s.ends_at,'server_now',t,'messages',out_messages);
end $$;
revoke all on function public.diz_live(text,uuid,text,uuid) from public,anon;
grant execute on function public.diz_live(text,uuid,text,uuid) to authenticated;
create function public.diz_inbox(p_archived boolean default false) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(items) order by items.last_at desc),'[]'::jsonb) from (
 select c.id,p.id as partner_id,p.display_name,p.username,m.body as last_body,coalesce(m.created_at,c.created_at) as last_at
 from diz_private.conversations c join public.diz_profiles p on p.id=case when c.a=auth.uid() then c.b else c.a end
 left join lateral(select body,created_at from diz_private.messages where conversation_id=c.id order by seq desc limit 1)m on true
 where auth.uid() is not null and diz_private.is_onboarded() and auth.uid() in(c.a,c.b) and not diz_private.blocked(c.a,c.b)
 and exists(select 1 from diz_private.birthdates b where b.user_id=p.id and date_part('year',age(current_date,b.birth_date)) between 18 and 90)
 and (exists(select 1 from diz_private.archives x where x.conversation_id=c.id and x.user_id=auth.uid()))=coalesce(p_archived,false)
 order by coalesce(m.created_at,c.created_at) desc limit 100)items
$$;
revoke all on function public.diz_inbox(boolean) from public,anon;
grant execute on function public.diz_inbox(boolean) to authenticated;
create function public.diz_thread(p_id uuid,p_action text default 'read',p_body text default null,p_nonce uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); c diz_private.conversations; other uuid; result jsonb;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(730186);
 select * into c from diz_private.conversations where id=p_id and actor in(a,b);
 if c.id is null or diz_private.blocked(c.a,c.b) then raise exception 'Not authorized' using errcode='42501'; end if;
 other:=case when c.a=actor then c.b else c.a end;
 if not exists(select 1 from diz_private.birthdates where user_id=other and date_part('year',age(current_date,birth_date)) between 18 and 90) then raise exception 'Not authorized' using errcode='42501'; end if;
 case p_action
 when 'read' then null;
 when 'send' then
  if p_nonce is null or p_body is null or char_length(btrim(p_body)) not between 1 and 2000 then raise exception 'Invalid message'; end if;
  if (select count(*) from diz_private.messages where author=actor and created_at>clock_timestamp()-interval '10 seconds')>=15 then raise exception 'Rate limited'; end if;
  insert into diz_private.messages(conversation_id,author,nonce,body) values(c.id,actor,p_nonce,btrim(p_body)) on conflict(author,nonce) do nothing;
 when 'archive' then insert into diz_private.archives(conversation_id,user_id) values(c.id,actor) on conflict do nothing;
 when 'unarchive' then delete from diz_private.archives where conversation_id=c.id and user_id=actor;
 else raise exception 'Invalid action';
 end case;
 select coalesce(jsonb_agg(to_jsonb(m) order by m.seq),'[]'::jsonb) into result from (select seq,author,body,created_at from diz_private.messages where conversation_id=c.id order by seq desc limit 100)m;
 return result;
end $$;
revoke all on function public.diz_thread(uuid,text,text,uuid) from public,anon;
grant execute on function public.diz_thread(uuid,text,text,uuid) to authenticated;
create function public.diz_safety(p_target uuid,p_action text,p_category text default null,p_detail text default '') returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not diz_private.is_onboarded() or p_target is null or actor=p_target then raise exception 'Not authorized' using errcode='42501'; end if;
 perform pg_advisory_xact_lock(730186);
 if p_action='block' then
  insert into diz_private.blocks(actor,target) values(actor,p_target) on conflict do nothing;
  update diz_private.live_sessions set status='ended',closed_at=clock_timestamp() where a=least(actor,p_target) and b=greatest(actor,p_target) and status in ('reserved','active');
 elsif p_action='report' then
  if (select count(*) from diz_private.reports where reporter=actor and created_at>clock_timestamp()-interval '1 hour')>=10 then raise exception 'Rate limited'; end if;
  insert into diz_private.reports(reporter,target,category,detail) values(actor,p_target,p_category,coalesce(p_detail,''));
 else raise exception 'Invalid action';
 end if;
end $$;
revoke all on function public.diz_safety(uuid,text,text,text) from public,anon;
grant execute on function public.diz_safety(uuid,text,text,text) to authenticated;
commit;
