-- APEX durable personal conversation organization and user support.
create table diz_private.apex_thread_preferences(
 conversation_id uuid not null references diz_private.conversations(id) on delete cascade,
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 pinned boolean not null default false, muted boolean not null default false,
 primary key(conversation_id,user_id)
);
create table diz_private.apex_support(
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.diz_profiles(id) on delete cascade,
 category text not null check(category in ('account','technical','privacy','safety','other')),
 subject text not null check(char_length(btrim(subject)) between 3 and 100),
 detail text not null check(char_length(btrim(detail)) between 10 and 2000),
 status text not null default 'open' check(status in ('open','reviewing','closed')),
 created_at timestamptz not null default now()
);
create index apex_support_owner on diz_private.apex_support(user_id,created_at desc);
alter table diz_private.apex_thread_preferences enable row level security;
alter table diz_private.apex_support enable row level security;
revoke all on diz_private.apex_thread_preferences,diz_private.apex_support from public,anon,authenticated;
create function diz_private.apex_tools(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); cid uuid; c diz_private.conversations; p diz_private.apex_thread_preferences; result jsonb; ticket uuid;
begin
 if actor is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='thread_preferences' then
  select coalesce(jsonb_object_agg(t.conversation_id::text,jsonb_build_object('pinned',t.pinned,'muted',t.muted)),'{}'::jsonb) into result
  from diz_private.apex_thread_preferences t join diz_private.conversations x on x.id=t.conversation_id
  where t.user_id=actor and actor in(x.a,x.b) and not diz_private.blocked(x.a,x.b);
  return result;
 elsif p_action='set_thread_preference' then
  cid:=(p_data->>'conversation_id')::uuid;
  select * into c from diz_private.conversations where id=cid and actor in(a,b);
  if c.id is null or not diz_private.can_see(case when c.a=actor then c.b else c.a end) then raise exception 'Not authorized' using errcode='42501';end if;
  if p_data->>'key' not in ('pinned','muted') or jsonb_typeof(p_data->'value') is distinct from 'boolean' then raise exception 'Invalid preference';end if;
  insert into diz_private.apex_thread_preferences(conversation_id,user_id,pinned,muted) values(cid,actor,case when p_data->>'key'='pinned' then (p_data->>'value')::boolean else false end,case when p_data->>'key'='muted' then (p_data->>'value')::boolean else false end)
  on conflict(conversation_id,user_id) do update set pinned=case when p_data->>'key'='pinned' then excluded.pinned else diz_private.apex_thread_preferences.pinned end,muted=case when p_data->>'key'='muted' then excluded.muted else diz_private.apex_thread_preferences.muted end returning * into p;
  return jsonb_build_object('pinned',p.pinned,'muted',p.muted);
 elsif p_action='support_list' then
  select coalesce(jsonb_agg(to_jsonb(t) order by t.created_at desc),'[]'::jsonb) into result from (select id,category,subject,detail,status,created_at from diz_private.apex_support where user_id=actor order by created_at desc limit 50)t;return result;
 elsif p_action='support_create' then
  perform pg_advisory_xact_lock(hashtextextended(actor::text,18403));
  if (select count(*) from diz_private.apex_support where user_id=actor and created_at>clock_timestamp()-interval '24 hours')>=5 then raise exception 'Rate limited';end if;
  insert into diz_private.apex_support(user_id,category,subject,detail) values(actor,p_data->>'category',btrim(p_data->>'subject'),btrim(p_data->>'detail')) returning id into ticket;return jsonb_build_object('id',ticket);
 elsif p_action='export_profile' then
  return jsonb_build_object('generated_at',now(),'profile',(select to_jsonb(p) from public.diz_profiles p where p.id=actor),'birth_date',(select birth_date from diz_private.birthdates where user_id=actor),'preferences',(select to_jsonb(p)-'user_id' from diz_private.preferences p where user_id=actor),'discovery_filters',(select to_jsonb(f)-'user_id' from diz_private.discovery_filters f where user_id=actor),'live_filters',(select to_jsonb(f)-'user_id' from public.diz_filters f where user_id=actor),'photo_slots',(select coalesce(jsonb_agg(jsonb_build_object('slot',slot)),'[]'::jsonb) from diz_private.profile_photos where user_id=actor),'sent_messages',(select coalesce(jsonb_agg(to_jsonb(m) order by m.created_at),'[]'::jsonb) from (select conversation_id,body,created_at,edited_at,deleted_at from diz_private.messages where author=actor order by created_at desc limit 1000)m),'scope','Profile, preferences and up to 1000 own private messages; not a complete data portability export');
 end if;
 raise exception 'Invalid action';
end $$;
create function public.apex_tools(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.apex_tools(p_action,p_data)$$;
revoke all on function public.apex_tools(text,jsonb),diz_private.apex_tools(text,jsonb) from public,anon,authenticated;
grant execute on function public.apex_tools(text,jsonb),diz_private.apex_tools(text,jsonb) to authenticated;
