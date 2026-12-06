-- DIZ-only development schema. Review and apply as a migration against an isolated local DIZ project.
-- Do not run against another application. Not yet executed or certified.
begin;
create schema if not exists diz_private;
revoke all on schema diz_private from public, anon, authenticated;
create table public.diz_profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 username text not null unique check (username ~ '^[a-z0-9_]{3,24}$'),
 display_name text not null check (char_length(btrim(display_name)) between 1 and 60),
 age integer not null check (age between 18 and 90),
 bio text not null default '' check (char_length(bio)<=280),
 avatar_url text,
 created_at timestamptz not null default now()
);
create table diz_private.birthdates (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 birth_date date not null
);
create table public.diz_filters (
 user_id uuid primary key references public.diz_profiles(id) on delete cascade,
 min_age integer not null check(min_age between 18 and 90),
 max_age integer not null check(max_age between 18 and 90 and max_age>=min_age),
 revision integer not null check(revision>0)
);
alter table public.diz_profiles enable row level security;
alter table diz_private.birthdates enable row level security;
alter table public.diz_filters enable row level security;
revoke all on public.diz_profiles,public.diz_filters from public,anon,authenticated;
revoke all on diz_private.birthdates from public,anon,authenticated;
grant select on public.diz_profiles,public.diz_filters to authenticated;
-- Only onboarded users can discover other profiles; private DOB not exposed.
create function diz_private.is_onboarded() returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from diz_private.birthdates where user_id=(select auth.uid()) and date_part('year',age(current_date,birth_date)) between 18 and 90)
$$;
revoke all on function diz_private.is_onboarded() from public,anon;
grant usage on schema diz_private to authenticated;
grant execute on function diz_private.is_onboarded() to authenticated;
create policy diz_profile_select on public.diz_profiles for select to authenticated
 using (id=(select auth.uid()) or (select diz_private.is_onboarded()));
create policy diz_filter_select on public.diz_filters for select to authenticated using (user_id=(select auth.uid()));
create function public.diz_create_profile(p_name text,p_username text,p_birth date) returns void
 language plpgsql security definer set search_path='' as $$
 declare actor uuid:=auth.uid(); years integer;
 begin
 if actor is null or not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null) then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_birth is null or p_birth>current_date then raise exception 'Invalid birth date'; end if;
 years:=date_part('year',age(current_date,p_birth))::integer;
 if years not between 18 and 90 then raise exception 'Invalid age'; end if;
 insert into public.diz_profiles(id,username,display_name,age) values(actor,lower(btrim(p_username)),btrim(p_name),years);
 insert into diz_private.birthdates(user_id,birth_date) values(actor,p_birth);
 end $$;
revoke all on function public.diz_create_profile(text,text,date) from public,anon;
grant execute on function public.diz_create_profile(text,text,date) to authenticated;
create function public.diz_update_bio(p_bio text) returns void language plpgsql security definer set search_path='' as $$
 begin
 if auth.uid() is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501'; end if;
 update public.diz_profiles set bio=p_bio where id=auth.uid();
 if not found then raise exception 'Profile unavailable'; end if;
 end $$;
revoke all on function public.diz_update_bio(text) from public,anon;
grant execute on function public.diz_update_bio(text) to authenticated;
create function public.diz_save_filter(p_min integer,p_max integer,p_expected integer) returns jsonb
 language plpgsql security definer set search_path='' as $$
 declare actor uuid:=auth.uid(); saved public.diz_filters;
 begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501'; end if;
 if p_min is null or p_max is null or p_expected is null or p_min<18 or p_max>90 or p_min>p_max or p_expected<0 then raise exception 'Invalid filter'; end if;
 if p_expected=0 then
 insert into public.diz_filters(user_id,min_age,max_age,revision) values(actor,p_min,p_max,1) on conflict(user_id) do nothing returning * into saved;
 else
 update public.diz_filters set min_age=p_min,max_age=p_max,revision=revision+1 where user_id=actor and revision=p_expected returning * into saved;
 end if;
 if saved.user_id is null then raise exception 'Revision conflict' using errcode='40001'; end if;
 return jsonb_build_object('min_age',saved.min_age,'max_age',saved.max_age,'revision',saved.revision);
 end $$;
revoke all on function public.diz_save_filter(integer,integer,integer) from public,anon;
grant execute on function public.diz_save_filter(integer,integer,integer) to authenticated;
commit;
