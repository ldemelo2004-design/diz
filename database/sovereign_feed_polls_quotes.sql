-- Polls and quotes use stable post identities and server-enforced visibility.
alter table diz_private.sovereign_posts add column quote_id bigint references diz_private.sovereign_posts(id) on delete set null check(quote_id is null or quote_id<id);
create table diz_private.sovereign_polls(post_id bigint primary key references diz_private.sovereign_posts(id) on delete cascade,closes_at timestamptz not null);
create table diz_private.sovereign_poll_options(post_id bigint references diz_private.sovereign_polls(post_id) on delete cascade,position int check(position between 1 and 4),label text not null,primary key(post_id,position));
create table diz_private.sovereign_votes(post_id bigint,actor uuid references public.diz_profiles(id) on delete cascade,position int not null,primary key(post_id,actor),foreign key(post_id,position) references diz_private.sovereign_poll_options(post_id,position) on delete cascade);
alter table diz_private.sovereign_polls enable row level security;
alter table diz_private.sovereign_poll_options enable row level security;
alter table diz_private.sovereign_votes enable row level security;
revoke all on diz_private.sovereign_polls,diz_private.sovereign_poll_options,diz_private.sovereign_votes from public,anon,authenticated;
create or replace function diz_private.sovereign_feed(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); pid bigint; item diz_private.sovereign_posts; mode text; k text; enabled boolean; parent bigint; body_text text; aud text; reply_rule text; client_nonce uuid; result jsonb; cursor_id bigint; author_filter uuid; media_ids uuid[]; media_item diz_private.sovereign_feed_assets; media_meta jsonb; options_list text[]; closes timestamptz; poll_hours int; vote_choice int; quoted bigint;
begin
 if me is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 pid:=nullif(p_data->>'id','')::bigint;
 if p_action='list' then
  mode:=coalesce(p_data->>'mode','all');if mode not in ('all','following','bookmarks','replies','author','post') then raise exception 'Invalid timeline';end if;
  cursor_id:=coalesce(nullif(p_data->>'before','')::bigint,9223372036854775807);author_filter:=nullif(p_data->>'author','')::uuid;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into result from (
   select p.id,p.author,p.body,p.audience,p.replies,p.parent_id,p.created_at,p.edited_at,u.display_name,u.username,u.avatar_url,
   (select coalesce(jsonb_agg(jsonb_build_object('path',m.path,'mime',m.mime,'bytes',m.bytes,'alt',m.alt) order by m.position),'[]'::jsonb) from diz_private.sovereign_feed_assets m where m.post_id=p.id and m.state='linked') as media,
   p.quote_id,case when p.quote_id is not null and diz_private.sovereign_can_read(p.quote_id) then (select jsonb_build_object('id',q.id,'body',left(q.body,500),'display_name',au.display_name,'username',au.username) from diz_private.sovereign_posts q join public.diz_profiles au on au.id=q.author where q.id=p.quote_id) else null end as quoted,
   (select jsonb_build_object('closes_at',poll.closes_at,'options',(select jsonb_agg(jsonb_build_object('position',o.position,'label',o.label,'votes',(select count(*) from diz_private.sovereign_votes v where v.post_id=p.id and v.position=o.position and diz_private.can_see(v.actor))) order by o.position) from diz_private.sovereign_poll_options o where o.post_id=p.id),'my_vote',(select v.position from diz_private.sovereign_votes v where v.post_id=p.id and v.actor=me)) from diz_private.sovereign_polls poll where poll.post_id=p.id) as poll,
   (select count(*) from diz_private.sovereign_reactions r where r.post_id=p.id and r.kind='like' and diz_private.can_see(r.actor)) as likes,
   (select count(*) from diz_private.sovereign_reactions r where r.post_id=p.id and r.kind='repost' and diz_private.can_see(r.actor)) as reposts,
   (select count(*) from diz_private.sovereign_posts child where child.parent_id=p.id and diz_private.sovereign_can_read(child.id)) as reply_count,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='like') liked,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='repost') reposted,
   exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='bookmark') saved
   from diz_private.sovereign_posts p join public.diz_profiles u on u.id=p.author
   where p.id<cursor_id and diz_private.sovereign_can_read(p.id)
   and not exists(select 1 from diz_private.sovereign_hidden h where h.actor=me and h.post_id=p.id)
   and ((mode='post' and p.id=pid) or (mode='replies' and p.parent_id=pid) or (mode='author' and p.author=author_filter and p.parent_id is null) or (mode='bookmarks' and exists(select 1 from diz_private.sovereign_reactions r where r.post_id=p.id and r.actor=me and r.kind='bookmark')) or (mode='all' and p.parent_id is null) or (mode='following' and p.parent_id is null and (p.author=me or exists(select 1 from diz_private.follows f where f.actor=me and f.target=p.author) or exists(select 1 from diz_private.sovereign_reactions r join diz_private.follows f on f.target=r.actor and f.actor=me where r.post_id=p.id and r.kind='repost' and diz_private.can_see(r.actor)))))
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
  if jsonb_typeof(coalesce(p_data->'media','[]'::jsonb)) is distinct from 'array' or jsonb_array_length(coalesce(p_data->'media','[]'::jsonb))>4 then raise exception 'Invalid media list';end if;
  select coalesce(array_agg(x::uuid),'{}') into media_ids from jsonb_array_elements_text(coalesce(p_data->'media','[]'::jsonb)) x;
  if cardinality(media_ids)<>(select count(distinct x) from unnest(media_ids) x) then raise exception 'Duplicate media';end if;
  foreach client_nonce in array media_ids loop
   select * into media_item from diz_private.sovereign_feed_assets where id=client_nonce and owner_id=me and state='pending' and created_at>now()-interval '15 minutes' for update;
   if not found then raise exception 'Not authorized' using errcode='42501';end if;
   select metadata into media_meta from storage.objects where bucket_id='diz-feed-media' and name=media_item.path;
   if media_meta is null or lower(split_part(media_meta->>'mimetype',';',1)) is distinct from media_item.mime or (media_meta->>'size')::int is distinct from media_item.bytes then raise exception 'Invalid stored media';end if;
  end loop;
  quoted:=nullif(p_data->>'quote_id','')::bigint;
  if quoted is not null and not diz_private.sovereign_can_read(quoted) then raise exception 'Not authorized' using errcode='42501';end if;
  if p_data?'poll' and p_data->'poll' is distinct from 'null'::jsonb then
   if jsonb_typeof(p_data->'poll'->'options') is distinct from 'array' or jsonb_array_length(p_data->'poll'->'options') not between 2 and 4 then raise exception 'Invalid poll';end if;
   select array(select btrim(x) from jsonb_array_elements_text(p_data->'poll'->'options') x) into options_list;
   if exists(select 1 from unnest(options_list) o where o is null or char_length(o) not between 1 and 80) or cardinality(options_list)<>(select count(distinct lower(o)) from unnest(options_list) o) then raise exception 'Invalid poll options';end if;
   poll_hours:=(p_data->'poll'->>'hours')::int;if poll_hours is null or poll_hours not in (1,6,24,72,168) then raise exception 'Invalid duration';end if;closes:=now()+make_interval(hours=>poll_hours);
  end if;
  client_nonce:=(p_data->>'nonce')::uuid;
  insert into diz_private.sovereign_posts(author,nonce,body,audience,replies,parent_id,quote_id) values(me,client_nonce,body_text,aud,reply_rule,parent,quoted) returning * into item;
  if options_list is not null then insert into diz_private.sovereign_polls values(item.id,closes);insert into diz_private.sovereign_poll_options(post_id,position,label) select item.id,n,options_list[n] from generate_subscripts(options_list,1) n;end if;
  update diz_private.sovereign_feed_assets m set state='linked',post_id=item.id,position=array_position(media_ids,m.id) where m.id=any(media_ids) and m.owner_id=me;
  return jsonb_build_object('id',item.id);
 end if;
 if pid is null or not diz_private.sovereign_can_read(pid) then raise exception 'Not authorized' using errcode='42501';end if;
 select * into item from diz_private.sovereign_posts where id=pid for update;
 if p_action='vote' then
  vote_choice:=(p_data->>'position')::int;
  if not exists(select 1 from diz_private.sovereign_polls p join diz_private.sovereign_poll_options o on o.post_id=p.post_id where p.post_id=pid and p.closes_at>now() and o.position=vote_choice) then raise exception 'Poll closed or invalid choice';end if;
  insert into diz_private.sovereign_votes(post_id,actor,position) values(pid,me,vote_choice) on conflict(post_id,actor) do nothing;
 elsif p_action='edit' then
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
