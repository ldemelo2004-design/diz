-- APEX moderation. No admin is provisioned automatically; assign through trusted database administration.
create table diz_private.apex_admins(user_id uuid primary key references auth.users(id) on delete cascade,created_at timestamptz not null default now());
create table diz_private.apex_sanctions(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.diz_profiles(id) on delete cascade,issued_by uuid references auth.users(id) on delete set null,kind text not null check(kind in ('warning','suspension','ban')),reason text not null check(char_length(btrim(reason)) between 5 and 500),expires_at timestamptz,created_at timestamptz not null default now(),revoked_at timestamptz,check(kind<>'suspension' or expires_at is not null));
create index apex_sanctions_user on diz_private.apex_sanctions(user_id,revoked_at,expires_at);
create table diz_private.apex_admin_audit(id uuid primary key default gen_random_uuid(),actor uuid references auth.users(id) on delete set null,action text not null,subject uuid not null,created_at timestamptz not null default now());
create table diz_private.apex_appeals(id uuid primary key default gen_random_uuid(),sanction_id uuid not null references diz_private.apex_sanctions(id) on delete cascade,user_id uuid not null references public.diz_profiles(id) on delete cascade,detail text not null check(char_length(btrim(detail)) between 10 and 1000),status text not null default 'open' check(status in ('open','upheld','overturned')),created_at timestamptz not null default now(),unique(sanction_id,user_id));
alter table diz_private.apex_admins enable row level security;
alter table diz_private.apex_sanctions enable row level security;
alter table diz_private.apex_admin_audit enable row level security;
alter table diz_private.apex_appeals enable row level security;
revoke all on diz_private.apex_admins,diz_private.apex_sanctions,diz_private.apex_admin_audit,diz_private.apex_appeals from public,anon,authenticated;
create function diz_private.apex_restricted(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from diz_private.apex_sanctions where user_id=p_user and kind in ('suspension','ban') and revoked_at is null and (expires_at is null or expires_at>now()))
$$;
revoke all on function diz_private.apex_restricted(uuid) from public,anon,authenticated;
create or replace function diz_private.is_onboarded() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from diz_private.birthdates where user_id=(select auth.uid()) and date_part('year',age(current_date,birth_date)) between 18 and 90) and not diz_private.apex_restricted(auth.uid())
$$;
create or replace function diz_private.can_see(p_target uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and diz_private.is_onboarded() and not diz_private.blocked(auth.uid(),p_target) and not diz_private.apex_restricted(p_target)
 and exists(select 1 from diz_private.birthdates where user_id=p_target and date_part('year',age(current_date,birth_date)) between 18 and 90)
$$;
create function diz_private.apex_moderation(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); is_admin boolean; result jsonb; target uuid; item uuid; s diz_private.apex_sanctions; appeal diz_private.apex_appeals; sanction_kind text; hours int;
begin
 if actor is null then raise exception 'Not authorized' using errcode='42501';end if;
 select exists(select 1 from diz_private.apex_admins where user_id=actor) and not diz_private.apex_restricted(actor) into is_admin;
 if p_action='status' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (
   select x.id,x.kind,x.reason,x.expires_at,x.created_at,x.revoked_at,(select status from diz_private.apex_appeals where sanction_id=x.id and user_id=actor) as appeal_status from diz_private.apex_sanctions x where x.user_id=actor order by x.created_at desc limit 20
  )r;return jsonb_build_object('admin',is_admin,'restricted',diz_private.apex_restricted(actor),'sanctions',result);
 elsif p_action='appeal' then
  item:=(p_data->>'id')::uuid;
  if not exists(select 1 from diz_private.apex_sanctions where id=item and user_id=actor) then raise exception 'Not authorized' using errcode='42501';end if;
  insert into diz_private.apex_appeals(sanction_id,user_id,detail) values(item,actor,btrim(p_data->>'detail')) on conflict(sanction_id,user_id) do nothing;return jsonb_build_object('ok',true);
 end if;
 if not is_admin then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='reports' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (select x.id,x.target,x.category,x.detail,x.created_at,p.username as target_username from diz_private.reports x join public.diz_profiles p on p.id=x.target order by x.created_at desc limit 100)r;return result;
 elsif p_action='support' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (select x.id,x.category,x.subject,x.detail,x.status,x.created_at,p.username from diz_private.apex_support x join public.diz_profiles p on p.id=x.user_id order by x.created_at desc limit 100)r;return result;
 elsif p_action='appeals' then
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into result from (select x.id,x.sanction_id,x.detail,x.status,x.created_at,p.username,s.kind,s.reason from diz_private.apex_appeals x join diz_private.apex_sanctions s on s.id=x.sanction_id join public.diz_profiles p on p.id=x.user_id order by x.created_at desc limit 100)r;return result;
 elsif p_action='support_status' then
  item:=(p_data->>'id')::uuid;if p_data->>'status' not in ('open','reviewing','closed') then raise exception 'Invalid status';end if;
  update diz_private.apex_support set status=p_data->>'status' where id=item;if not found then raise exception 'Not found';end if;
 elsif p_action='sanction' then
  item:=(p_data->>'report_id')::uuid;
  select x.target into target from diz_private.reports x where x.id=item;
  if target is null or target=actor or exists(select 1 from diz_private.apex_admins where user_id=target) then raise exception 'Invalid target';end if;
  sanction_kind:=p_data->>'kind';hours:=coalesce((p_data->>'hours')::int,24);
  if sanction_kind not in ('warning','suspension','ban') or hours<1 or hours>720 then raise exception 'Invalid sanction';end if;
  perform pg_advisory_xact_lock(730186);
  insert into diz_private.apex_sanctions(user_id,issued_by,kind,reason,expires_at) values(target,actor,sanction_kind,btrim(p_data->>'reason'),case when sanction_kind='suspension' then now()+make_interval(hours=>hours) else null end) returning * into s;
  if sanction_kind in ('suspension','ban') then
   delete from diz_private.live_queue where user_id=target;
   update diz_private.live_sessions set status='ended',closed_at=clock_timestamp() where target in(a,b) and status in ('reserved','active');
   delete from diz_private.presence where user_id=target;
  end if;
  item:=s.id;
 elsif p_action in ('uphold','overturn') then
  item:=(p_data->>'id')::uuid;perform pg_advisory_xact_lock(730186);
  update diz_private.apex_appeals set status=case when p_action='uphold' then 'upheld' else 'overturned' end where id=item and status='open' returning * into appeal;
  if appeal.id is null then raise exception 'Appeal unavailable';end if;
  if p_action='overturn' then update diz_private.apex_sanctions set revoked_at=now() where id=appeal.sanction_id and revoked_at is null;end if;
 else raise exception 'Invalid action';end if;
 insert into diz_private.apex_admin_audit(actor,action,subject) values(actor,p_action,item);return jsonb_build_object('ok',true);
end $$;
create function public.apex_moderation(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.apex_moderation(p_action,p_data)$$;
revoke all on function public.apex_moderation(text,jsonb),diz_private.apex_moderation(text,jsonb) from public,anon,authenticated;
grant execute on function public.apex_moderation(text,jsonb),diz_private.apex_moderation(text,jsonb) to authenticated;
