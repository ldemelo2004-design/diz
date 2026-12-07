-- SOCIAL SOVEREIGN: private, bounded, server-authorized social publishing.
create table diz_private.sovereign_posts(
 id bigint generated always as identity primary key, author uuid not null references public.diz_profiles(id) on delete cascade,
 nonce uuid not null, body text not null check(char_length(btrim(body)) between 1 and 2000),
 audience text not null check(audience in ('all','followers','mutual')), replies text not null check(replies in ('all','followers','none')),
 parent_id bigint references diz_private.sovereign_posts(id) on delete cascade,
 created_at timestamptz not null default now(),edited_at timestamptz,deleted_at timestamptz,
 unique(author,nonce),check(parent_id is null or parent_id<id));
create index sovereign_posts_author on diz_private.sovereign_posts(author,id desc);
create index sovereign_posts_parent on diz_private.sovereign_posts(parent_id,id desc);
create table diz_private.sovereign_reactions(post_id bigint references diz_private.sovereign_posts(id) on delete cascade,actor uuid references public.diz_profiles(id) on delete cascade,kind text check(kind in ('like','repost','bookmark')),primary key(post_id,actor,kind));
create index sovereign_reactions_actor on diz_private.sovereign_reactions(actor,kind,post_id desc);
create table diz_private.sovereign_hidden(actor uuid references public.diz_profiles(id) on delete cascade,post_id bigint references diz_private.sovereign_posts(id) on delete cascade,primary key(actor,post_id));
alter table diz_private.sovereign_posts enable row level security;
alter table diz_private.sovereign_reactions enable row level security;
alter table diz_private.sovereign_hidden enable row level security;
revoke all on diz_private.sovereign_posts,diz_private.sovereign_reactions,diz_private.sovereign_hidden from public,anon,authenticated;
create function diz_private.sovereign_can_read(pid bigint) returns boolean language sql stable security definer set search_path='' as $$
 with recursive ancestry as (
 select p.id,p.author,p.audience,p.parent_id,p.deleted_at,1 depth from diz_private.sovereign_posts p where p.id=pid
 union all select p.id,p.author,p.audience,p.parent_id,p.deleted_at,a.depth+1 from diz_private.sovereign_posts p join ancestry a on p.id=a.parent_id where a.depth<16
 )
 select diz_private.is_onboarded() and exists(select 1 from ancestry) and not exists(select 1 from ancestry a where a.deleted_at is not null or not diz_private.can_see(a.author) or (a.depth=16 and a.parent_id is not null) or not (a.author=auth.uid() or a.audience='all' or (exists(select 1 from diz_private.follows f where f.actor=auth.uid() and f.target=a.author) and (a.audience='followers' or exists(select 1 from diz_private.follows f where f.actor=a.author and f.target=auth.uid())))));
$$;
revoke all on function diz_private.sovereign_can_read(bigint) from public,anon,authenticated;
create function diz_private.sovereign_feed(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); pid bigint; item diz_private.sovereign_posts; mode text; k text; enabled boolean; parent bigint; body_text text; aud text; reply_rule text; client_nonce uuid; result jsonb; cursor_id bigint; author_filter uuid;
begin
 if me is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 pid:=nullif(p_data->>'id','')::bigint;
 if p_action='list' then
  mode:=coalesce(p_data->>'mode','all');if mode not in ('all','following','bookmarks','replies','author') then raise exception 'Invalid timeline';end if;
  cursor_id:=coalesce(nullif(p_data->>'before','')::bigint,9223372036854775807);author_filter:=nullif(p_data->>'author','')::uuid;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into result from (
   select p.id,p.author,p.body,p.audience,p.replies,p.parent_id,p.created_at,p.edited_at,u.display_name,u.username,u.avatar_url,
   (select count(*) from diz_private.sovereign_reactions r where r.post_id=p.id and r.kind='like' and diz_private.can_see(r.actor)) as likes,
   (select count(*) from diz_private.sovereign_reactions r where r.post_id=p.id and r.kind='repost' and diz_private.can_see(r.actor)) as reposts,
   (select count(*) from diz_private.sovereign_posts child where child.parent_id=p.id and diz_private.sovereign_can_read(child.id)) as reply_count,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='like') liked,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='repost') reposted,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='bookmark') saved
   from diz_private.sovereign_posts p join public.diz_profiles u on u.id=p.author
   where p.id<cursor_id and diz_private.sovereign_can_read(p.id)
   and not exists(select 1 from diz_private.sovereign_hidden h where h.actor=me and h.post_id=p.id)
   and ((mode='replies' and p.parent_id=pid) or (mode='author' and p.author=author_filter and p.parent_id is null) or (mode='bookmarks' and exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='bookmark')) or (mode='all' and p.parent_id is null) or (mode='following' and p.parent_id is null and (p.author=me or exists(select 1 from diz_private.follows f where f.actor=me and f.target=p.author) or exists(select 1 from diz_private.sovereign_reactions r join diz_private.follows f on f.target=r.actor and f.actor=me where r.post_id=p.id and r.kind='repost' and diz_private.can_see(r.actor)))))
   and (coalesce(p_data->>'query','')='' or strpos(lower(p.body),lower(left(p_data->>'query',120)))>0 or strpos(lower(u.username),lower(left(p_data->>'query',120)))>0)
   order by p.id desc limit 30) q;
  return result;
 end if;
 perform pg_advisory_xact_lock(hashtextextended(me::text,8601));
 if p_action='create' then
  client_nonce:=(p_data->>'nonce')::uuid;body_text:=btrim(p_data->>'body');aud:=coalesce(p_data->>'audience','all');reply_rule:=coalesce(p_data->>'replies','all');parent:=nullif(p_data->>'parent_id','')::bigint;
  select * into item from diz_private.sovereign_posts where author=me and nonce=client_nonce;
  if found then return jsonb_build_object('id',item.id);end if;
  if (select count(*) from diz_private.sovereign_posts where author=me and created_at>now()-interval '1 hour')>=30 then raise exception 'Rate limited';end if;
  if parent is not null then
   if not diz_private.sovereign_can_read(parent) then raise exception 'Not authorized' using errcode='42501';end if;
   select * into item from diz_private.sovereign_posts where id=parent;
   if item.author<>me and (item.replies='none' or (item.replies='followers' and not exists(select 1 from diz_private.follows f where f.actor=me and f.target=item.author))) then raise exception 'Replies restricted' using errcode='42501';end if;
   -- Bound reply depth to one level for this release.
   if item.parent_id is not null then raise exception 'Reply to original post';end if;
  end if;
  insert into diz_private.sovereign_posts(author,nonce,body,audience,replies,parent_id) values(me,client_nonce,body_text,aud,reply_rule,parent) returning * into item;
  return jsonb_build_object('id',item.id);
 end if;
 if pid is null or not diz_private.sovereign_can_read(pid) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into item from diz_private.sovereign_posts where id=pid for update;
 if p_action='edit' then
  if item.author<>me then raise exception 'Not authorized' using errcode='42501';end if;
  update diz_private.sovereign_posts set body=btrim(p_data->>'body'),edited_at=now() where id=pid;
 elsif p_action='delete' then
  if item.author<>me then raise exception 'Not authorized' using errcode='42501';end if;
  update diz_private.sovereign_posts set deleted_at=now() where id=pid;
 elsif p_action='react' then
  k:=p_data->>'kind';if k is null or k not in ('like','repost','bookmark') or jsonb_typeof(p_data->'enabled') is distinct from 'boolean' then raise exception 'Invalid action';end if;
  enabled:=(p_data->>'enabled')::boolean;
  if enabled then insert into diz_private.sovereign_reactions values(pid,me,k) on conflict do nothing;else delete from diz_private.sovereign_reactions where post_id=pid and actor=me and kind=k;end if;
 elsif p_action='hide' then insert into diz_private.sovereign_hidden values(me,pid) on conflict do nothing;
 elsif p_action='report' then
  if item.author=me then raise exception 'Invalid report';end if;
  if (select count(*) from diz_private.reports where reporter=me and created_at>now()-interval '1 hour')>=10 then raise exception 'Rate limited';end if;
  insert into diz_private.reports(reporter,target,category,detail) values(me,item.author,'outro',left('Publicação # '||pid||': '||coalesce(p_data->>'reason',''),1000));
 else raise exception 'Invalid action';end if;
 return jsonb_build_object('ok',true);
end$$;
create function public.sovereign_feed(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.sovereign_feed(p_action,p_data)$$;
revoke all on function public.sovereign_feed(text,jsonb),diz_private.sovereign_feed(text,jsonb) from public,anon,authenticated;
grant execute on function public.sovereign_feed(text,jsonb),diz_private.sovereign_feed(text,jsonb) to authenticated;
