create table diz_private.absolute_turn_grants(user_id uuid primary key references public.diz_profiles(id) on delete cascade,issued_at timestamptz not null default now());
alter table diz_private.absolute_turn_grants enable row level security;
revoke all on diz_private.absolute_turn_grants from public,anon,authenticated;
create function diz_private.absolute_turn_grant() returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); accepted uuid;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 insert into diz_private.absolute_turn_grants(user_id) values(actor) on conflict(user_id) do update set issued_at=clock_timestamp() where diz_private.absolute_turn_grants.issued_at<clock_timestamp()-interval '15 seconds' returning user_id into accepted;
 if accepted is null then raise exception 'Rate limited' using errcode='42501';end if;
 return true;
end$$;
create function public.absolute_turn_grant() returns boolean language sql security invoker set search_path='' as $$select diz_private.absolute_turn_grant()$$;
revoke all on function diz_private.absolute_turn_grant(),public.absolute_turn_grant() from public,anon,authenticated;
grant execute on function diz_private.absolute_turn_grant(),public.absolute_turn_grant() to authenticated;
