-- Universal live message actions for text and video. Existing matching and transport stay intact.
alter table diz_private.live_messages add column if not exists edited_at timestamptz,
 add column if not exists deleted_at timestamptz,
 add column if not exists reply_to bigint references diz_private.live_messages(seq) on delete set null;
create table if not exists diz_private.live_message_reactions(
 message_seq bigint not null references diz_private.live_messages(seq) on delete cascade,
 user_id uuid not null references public.diz_profiles(id) on delete cascade,
 emoji text not null check(emoji in ('❤️','👍','😂','😮','😢')),
 primary key(message_seq,user_id)
);
alter table diz_private.live_message_reactions enable row level security;
revoke all on diz_private.live_message_reactions from public,anon,authenticated;
-- Patch only the shared message projection, fail closed if the existing definition has changed.
do $patch$
declare src text; old_projection text:='select seq,author,body,created_at from diz_private.live_messages where session_id=s.id order by seq desc limit 100';
 new_projection text:=$projection$select lm.seq,lm.author,lm.body,lm.created_at,lm.edited_at,lm.deleted_at,lm.reply_to,
 case when lm.deleted_at is null and parent.deleted_at is null then parent.body else null end as reply_body,
 case when lm.deleted_at is not null then '[]'::jsonb else coalesce((select jsonb_agg(jsonb_build_object('author',r.user_id,'emoji',r.emoji) order by r.user_id) from diz_private.live_message_reactions r where r.message_seq=lm.seq),'[]'::jsonb) end as reactions
 from diz_private.live_messages lm left join diz_private.live_messages parent on parent.seq=lm.reply_to and parent.session_id=lm.session_id
 where lm.session_id=s.id order by lm.seq desc limit 100$projection$;
begin
 select pg_get_functiondef('diz_private.absolute_live_core(text,text,uuid,text,uuid)'::regprocedure) into src;
 if strpos(src,old_projection)=0 then raise exception 'Live projection changed; review migration';end if;
 execute replace(src,old_projection,new_projection);
end$patch$;
create or replace function diz_private.universal_live_message(p_action text,p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); sid uuid:=(p_data->>'session_id')::uuid; mode_name text:=p_data->>'mode';
 s diz_private.live_sessions; m diz_private.live_messages; other_user uuid; stamp timestamptz;
 target_seq bigint:=nullif(p_data->>'seq','')::bigint; parent_seq bigint:=nullif(p_data->>'reply_to','')::bigint;
 body_text text:=btrim(coalesce(p_data->>'body','')); nonce_id uuid; emoji_text text:=p_data->>'emoji'; result jsonb;
begin
 if me is null or not diz_private.is_onboarded() or mode_name not in ('text','video') or mode_name is null or sid is null then raise exception 'Not authorized' using errcode='42501';end if;
 perform pg_advisory_xact_lock(730186); stamp:=clock_timestamp();
 select * into s from diz_private.live_sessions where id=sid and mode=mode_name and me in(a,b) and status='active' and ends_at>stamp;
 if not found then raise exception 'Session unavailable' using errcode='42501';end if;
 other_user:=case when s.a=me then s.b else s.a end;
 if not diz_private.can_see(other_user) or not exists(select 1 from diz_private.birthdates where user_id=other_user and date_part('year',age(current_date,birth_date)) between 18 and 90) then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='send' then
  nonce_id:=(p_data->>'nonce')::uuid;
  if nonce_id is null or char_length(body_text) not between 1 and 2000 then raise exception 'Invalid message';end if;
  select * into m from diz_private.live_messages where author=me and nonce=nonce_id;
  if found then
   if m.session_id<>sid or m.reply_to is distinct from parent_seq or m.deleted_at is not null or m.body<>body_text then raise exception 'Invalid nonce';end if;
  else
   if parent_seq is not null and not exists(select 1 from diz_private.live_messages where session_id=sid and seq=parent_seq and deleted_at is null) then raise exception 'Invalid reply';end if;
   result:=diz_private.absolute_live_core(mode_name,'send',sid,body_text,nonce_id);
   if result->>'state'<>'active' or result->>'id'<>sid::text then raise exception 'Session unavailable' using errcode='42501';end if;
   update diz_private.live_messages set reply_to=parent_seq where session_id=sid and author=me and nonce=nonce_id;
   if not found then raise exception 'Message not confirmed';end if;
  end if;
 elsif p_action in ('edit','delete','react') then
  select * into m from diz_private.live_messages where seq=target_seq and session_id=sid;
  if not found then raise exception 'Message unavailable' using errcode='42501';end if;
  if p_action='delete' then
   if m.author<>me then raise exception 'Not authorized' using errcode='42501';end if;
   update diz_private.live_messages set body='Mensagem apagada',deleted_at=stamp where seq=m.seq and deleted_at is null;
   delete from diz_private.live_message_reactions where message_seq=m.seq;
  elsif p_action='edit' then
   if m.author<>me or m.deleted_at is not null or m.created_at<=stamp-interval '15 minutes' or char_length(body_text) not between 1 and 2000 then raise exception 'Not authorized' using errcode='42501';end if;
   if m.edited_at is distinct from nullif(p_data->>'expected_edited_at','')::timestamptz then raise exception 'Revision conflict' using errcode='40001';end if;
   update diz_private.live_messages set body=body_text,edited_at=stamp where seq=m.seq;
  else
   if m.deleted_at is not null then raise exception 'Message unavailable' using errcode='42501';end if;
   if emoji_text is null then delete from diz_private.live_message_reactions where message_seq=m.seq and user_id=me;
   elsif emoji_text in ('❤️','👍','😂','😮','😢') then insert into diz_private.live_message_reactions values(m.seq,me,emoji_text) on conflict(message_seq,user_id) do update set emoji=excluded.emoji;
   else raise exception 'Invalid reaction';end if;
  end if;
 else raise exception 'Invalid action';end if;
 return diz_private.absolute_live_core(mode_name,'poll',sid,null,null);
end$$;
create or replace function public.universal_live_message(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.universal_live_message(p_action,p_data)$$;
revoke all on function public.universal_live_message(text,jsonb),diz_private.universal_live_message(text,jsonb) from public,anon,authenticated;
grant execute on function public.universal_live_message(text,jsonb),diz_private.universal_live_message(text,jsonb) to authenticated;
