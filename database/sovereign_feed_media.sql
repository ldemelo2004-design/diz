-- Bounded private feed media, atomically linked only to confirmed posts.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('diz-feed-media','diz-feed-media',false,1572864,array['image/jpeg','video/mp4','video/webm']);
create table diz_private.sovereign_feed_assets(id uuid primary key,owner_id uuid not null references public.diz_profiles(id) on delete cascade,path text not null unique,mime text not null check(mime in ('image/jpeg','video/mp4','video/webm')),bytes int not null check(bytes between 1 and 1572864),alt text not null default '' check(char_length(alt)<=400),state text not null default 'pending' check(state in ('pending','linked','revoked')),post_id bigint references diz_private.sovereign_posts(id) on delete cascade,position int,created_at timestamptz not null default now(),check((state='linked')=(post_id is not null)));
create index sovereign_feed_assets_post on diz_private.sovereign_feed_assets(post_id,position);
create index sovereign_feed_assets_owner on diz_private.sovereign_feed_assets(owner_id,created_at);
alter table diz_private.sovereign_feed_assets enable row level security;
revoke all on diz_private.sovereign_feed_assets from public,anon,authenticated;
create function diz_private.sovereign_asset_access(p_path text,p_action text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and diz_private.is_onboarded() and exists(select 1 from diz_private.sovereign_feed_assets m where m.path=p_path and (
 (p_action='insert' and m.owner_id=auth.uid() and m.state='pending' and m.created_at>now()-interval '15 minutes') or
 (p_action='select' and ((m.owner_id=auth.uid() and m.state='pending') or (m.state='linked' and diz_private.sovereign_can_read(m.post_id)))) or
 (p_action='delete' and m.owner_id=auth.uid() and (m.state='revoked' or (m.state='pending' and m.created_at<now()-interval '15 minutes') or (m.state='linked' and exists(select 1 from diz_private.sovereign_posts p where p.id=m.post_id and p.deleted_at is not null))))
 ));
$$;
revoke all on function diz_private.sovereign_asset_access(text,text) from public,anon,authenticated;
grant execute on function diz_private.sovereign_asset_access(text,text) to authenticated;
create policy sovereign_asset_insert on storage.objects for insert to authenticated with check(bucket_id='diz-feed-media' and diz_private.sovereign_asset_access(name,'insert'));
create policy sovereign_asset_select on storage.objects for select to authenticated using(bucket_id='diz-feed-media' and diz_private.sovereign_asset_access(name,'select'));
create policy sovereign_asset_delete on storage.objects for delete to authenticated using(bucket_id='diz-feed-media' and diz_private.sovereign_asset_access(name,'delete'));
create function diz_private.sovereign_assets(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); aid uuid; mt text; sz int; row_asset diz_private.sovereign_feed_assets; result jsonb;
begin
 if me is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 if p_action='cleanup' then
  select coalesce(jsonb_agg(x.path),'[]'::jsonb) into result from (select m.path from diz_private.sovereign_feed_assets m left join diz_private.sovereign_posts p on p.id=m.post_id where m.owner_id=me and (m.state='revoked' or (m.state='pending' and m.created_at<now()-interval '15 minutes') or p.deleted_at is not null) and exists(select 1 from storage.objects o where o.bucket_id='diz-feed-media' and o.name=m.path) limit 100)x;return result;
 end if;
 aid:=(p_data->>'id')::uuid;perform pg_advisory_xact_lock(hashtextextended(me::text,8601));
 if p_action='reserve' then
  mt:=p_data->>'mime';sz:=(p_data->>'bytes')::int;
  if aid is null or mt is null or mt not in ('image/jpeg','video/mp4','video/webm') or sz is null or sz<1 or sz>(case when mt='image/jpeg' then 184320 else 1572864 end) then raise exception 'Invalid media';end if;
  select * into row_asset from diz_private.sovereign_feed_assets where id=aid and owner_id=me;
  if not found then
   if (select count(*) from diz_private.sovereign_feed_assets where owner_id=me and created_at>now()-interval '1 hour')>=20 then raise exception 'Rate limited';end if;
   if coalesce((select sum(bytes) from diz_private.sovereign_feed_assets where owner_id=me and (state='linked' or (state='pending' and created_at>now()-interval '15 minutes'))),0)+sz>52428800 then raise exception 'Media quota exceeded';end if;
   insert into diz_private.sovereign_feed_assets(id,owner_id,path,mime,bytes,alt) values(aid,me,me::text||'/'||aid::text,mt,sz,left(coalesce(p_data->>'alt',''),400)) returning * into row_asset;
  end if;
  if row_asset.state<>'pending' or row_asset.mime<>mt or row_asset.bytes<>sz or row_asset.created_at<=now()-interval '15 minutes' then raise exception 'Invalid reservation';end if;
  return jsonb_build_object('path',row_asset.path);
 elsif p_action='abandon' then
  update diz_private.sovereign_feed_assets set state='revoked' where id=aid and owner_id=me and state='pending' returning * into row_asset;
  return jsonb_build_object('path',row_asset.path);
 end if;
 raise exception 'Invalid action';
end$$;
create function public.sovereign_assets(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select diz_private.sovereign_assets(p_action,p_data)$$;
revoke all on function public.sovereign_assets(text,jsonb),diz_private.sovereign_assets(text,jsonb) from public,anon,authenticated;
grant execute on function public.sovereign_assets(text,jsonb),diz_private.sovereign_assets(text,jsonb) to authenticated;
create or replace function diz_private.sovereign_feed(p_action text,p_data jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); pid bigint; item diz_private.sovereign_posts; mode text; k text; enabled boolean; parent bigint; body_text text; aud text; reply_rule text; client_nonce uuid; result jsonb; cursor_id bigint; author_filter uuid; media_ids uuid[]; media_item diz_private.sovereign_feed_assets; media_meta jsonb;
begin
 if me is null or not diz_private.is_onboarded() then raise exception 'Not authorized' using errcode='42501';end if;
 pid:=nullif(p_data->>'id','')::bigint;
 if p_action='list' then
  mode:=coalesce(p_data->>'mode','all');if mode not in ('all','following','bookmarks','replies','author') then raise exception 'Invalid timeline';end if;
  cursor_id:=coalesce(nullif(p_data->>'before','')::bigint,9223372036854775807);author_filter:=nullif(p_data->>'author','')::uuid;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.id desc),'[]'::jsonb) into result from (
   select p.id,p.author,p.body,p.audience,p.replies,p.parent_id,p.created_at,p.edited_at,u.display_name,u.username,u.avatar_url,
   (select coalesce(jsonb_agg(jsonb_build_object('path',m.path,'mime',m.mime,'bytes',m.bytes,'alt',m.alt) order by m.position),'[]'::jsonb) from diz_private.sovereign_feed_assets m where m.post_id=p.id and m.state='linked') as media,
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
  if jsonb_typeof(coalesce(p_data->'media','[]'::jsonb)) is distinct from 'array' or jsonb_array_length(coalesce(p_data->'media','[]'::jsonb))>4 then raise exception 'Invalid media list';end if;
  select coalesce(array_agg(x::uuid),'{}') into media_ids from jsonb_array_elements_text(coalesce(p_data->'media','[]'::jsonb)) x;
  if cardinality(media_ids)<>(select count(distinct x) from unnest(media_ids) x) then raise exception 'Duplicate media';end if;
  foreach client_nonce in array media_ids loop
   select * into media_item from diz_private.sovereign_feed_assets where id=client_nonce and owner_id=me and state='pending' and created_at>now()-interval '15 minutes' for update;
   if not found then raise exception 'Not authorized' using errcode='42501';end if;
   select metadata into media_meta from storage.objects where bucket_id='diz-feed-media' and name=media_item.path;
   if media_meta is null or lower(split_part(media_meta->>'mimetype',';',1)) is distinct from media_item.mime or (media_meta->>'size')::int is distinct from media_item.bytes then raise exception 'Invalid stored media';end if;
  end loop;
  client_nonce:=(p_data->>'nonce')::uuid;
  insert into diz_private.sovereign_posts(author,nonce,body,audience,replies,parent_id) values(me,client_nonce,body_text,aud,reply_rule,parent) returning * into item;
  update diz_private.sovereign_feed_assets m set state='linked',post_id=item.id,position=array_position(media_ids,m.id) where m.id=any(media_ids) and m.owner_id=me;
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
