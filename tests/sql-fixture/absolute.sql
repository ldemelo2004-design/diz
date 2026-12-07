-- Isolated synthetic accounts. Assertions fail the workflow. No remote Supabase writes.
insert into auth.users(id,email_confirmed_at) values('10000000-0000-4000-8000-000000000001',now()),('10000000-0000-4000-8000-000000000002',now()),('10000000-0000-4000-8000-000000000003',now());
insert into diz_private.absolute_places(id,country,region,city,search_name,lat,lon,source) values('ibge:3537305','Brasil','São Paulo','Penápolis','penapolis',-21.42,-50.08,'IBGE-derived'),('ibge:3550308','Brasil','São Paulo','São Paulo','sao paulo',-23.55,-46.63,'IBGE-derived'),('fixture:neighbor','Brasil','São Paulo','Município vizinho','municipio vizinho',-21.45,-50.12,'IBGE-derived'),('geonames:5128581','United States','New York','New York City','new york city',null,null,'GeoNames');
set role authenticated;
do $test$
declare a uuid:='10000000-0000-4000-8000-000000000001';b uuid:='10000000-0000-4000-8000-000000000002';c uuid:='10000000-0000-4000-8000-000000000003';u uuid; x jsonb; sid uuid; cid uuid; item uuid:='10000000-0000-4000-8000-000000000009';seq bigint;
begin
 foreach u in array array[a,b,c] loop perform set_config('request.jwt.claim.sub',u::text,true);perform public.diz_create_profile('Fixture','fixture_'||right(u::text,3),'1999-01-01');end loop;
 perform set_config('request.jwt.claim.sub',a::text,true);
 declare p_id bigint; np bigint; n uuid:='10000000-0000-4000-8000-000000000081'; begin
  if (public.sovereign_username('check','{"username":"FIXTURE_002"}')->>'available')::boolean then raise exception 'case-normalized duplicate available';end if;
  perform public.sovereign_username('save','{"username":"fixture_long_identity_1234567890123456789012345","expected":"fixture_001"}');
  begin perform public.sovereign_username('save','{"username":"fixture_002","expected":"fixture_long_identity_1234567890123456789012345"}');raise exception 'duplicate username accepted';exception when unique_violation then null;end;
  perform public.sovereign_username('save','{"username":"fixture_001","expected":"fixture_long_identity_1234567890123456789012345"}');
  p_id:=(public.sovereign_feed('create',jsonb_build_object('nonce',n,'body','Fixture post','audience','followers','replies','all'))->>'id')::bigint;
  np:=(public.sovereign_feed('create',jsonb_build_object('nonce',n,'body','Fixture post','audience','followers','replies','all'))->>'id')::bigint;
  if p_id is distinct from np then raise exception 'publication retry duplicated';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  if jsonb_array_length(public.sovereign_feed('list'))<>0 then raise exception 'private audience leaked';end if;
  begin perform public.sovereign_feed('react',jsonb_build_object('id',p_id,'kind','like','enabled',true));raise exception 'unauthorized reaction';exception when insufficient_privilege then null;end;
  perform public.nexus_social('follow',jsonb_build_object('target_id',a));
  if jsonb_array_length(public.sovereign_feed('list'))<>1 then raise exception 'followers audience not visible';end if;
  perform public.sovereign_feed('react',jsonb_build_object('id',p_id,'kind','like','enabled',true));
  perform public.sovereign_feed('react',jsonb_build_object('id',p_id,'kind','like','enabled',true));
  perform public.sovereign_feed('react',jsonb_build_object('id',p_id,'kind','bookmark','enabled',true));
  if (public.sovereign_feed('list')->0->>'likes')::int<>1 then raise exception 'like count duplicate';end if;
  if jsonb_array_length(public.sovereign_feed('list','{"mode":"bookmarks"}'))<>1 then raise exception 'bookmark missing';end if;
  perform public.nexus_social('unfollow',jsonb_build_object('target_id',a));
  if jsonb_array_length(public.sovereign_feed('list','{"mode":"bookmarks"}'))<>0 then raise exception 'bookmark bypasses audience';end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  -- Compressed feed asset metadata and audience-restricted object access.
  declare aid uuid:='10000000-0000-4000-8000-000000000084';asset_path text;asset_post bigint;begin
   asset_path:=public.sovereign_assets('reserve',jsonb_build_object('id',aid,'mime','image/jpeg','bytes',100,'alt','Fixture image'))->>'path';
   insert into storage.objects(bucket_id,name,owner_id,metadata) values('diz-feed-media',asset_path,a::text,'{"mimetype":"image/jpeg","size":100}');
   perform set_config('request.jwt.claim.sub',b::text,true);
   if exists(select 1 from storage.objects where bucket_id='diz-feed-media' and name=asset_path) then raise exception 'pending media leaked';end if;
   perform set_config('request.jwt.claim.sub',a::text,true);
   asset_post:=(public.sovereign_feed('create',jsonb_build_object('nonce','10000000-0000-4000-8000-000000000085','body','Private asset','audience','followers','media',jsonb_build_array(aid)))->>'id')::bigint;
   if public.sovereign_feed('list',jsonb_build_object('mode','post','id',asset_post))->0->'media'->0->>'path' is distinct from asset_path then raise exception 'asset reference missing';end if;
   perform set_config('request.jwt.claim.sub',b::text,true);
   if exists(select 1 from storage.objects where bucket_id='diz-feed-media' and name=asset_path) then raise exception 'private feed media leaked';end if;
   perform set_config('request.jwt.claim.sub',a::text,true);
   perform public.sovereign_feed('delete',jsonb_build_object('id',asset_post));
   if not (public.sovereign_assets('cleanup') ? asset_path) then raise exception 'deleted feed asset not eligible for cleanup';end if;
  end;
  -- Poll idempotency and quote access follow the current audience.
  declare poll_id bigint; quote_id bigint; begin
   poll_id:=(public.sovereign_feed('create','{"nonce":"10000000-0000-4000-8000-000000000082","body":"Poll test","poll":{"options":["One","Two"],"hours":1}}')->>'id')::bigint;
   perform public.sovereign_feed('vote',jsonb_build_object('id',poll_id,'position',1));
   perform public.sovereign_feed('vote',jsonb_build_object('id',poll_id,'position',2));
   if (public.sovereign_feed('list',jsonb_build_object('mode','post','id',poll_id))->0->'poll'->>'my_vote')::int<>1 then raise exception 'poll retry changed vote';end if;
   quote_id:=(public.sovereign_feed('create',jsonb_build_object('nonce','10000000-0000-4000-8000-000000000083','body','Quote fixture','quote_id',p_id))->>'id')::bigint;
   perform set_config('request.jwt.claim.sub',b::text,true);
   if public.sovereign_feed('list',jsonb_build_object('mode','post','id',quote_id))->0->'quoted' is distinct from 'null'::jsonb then raise exception 'quote leaked private post';end if;
   perform set_config('request.jwt.claim.sub',a::text,true);
   perform public.sovereign_feed('delete',jsonb_build_object('id',poll_id));
   perform public.sovereign_feed('delete',jsonb_build_object('id',quote_id));
  end;
  perform public.sovereign_feed('delete',jsonb_build_object('id',p_id));
  if jsonb_array_length(public.sovereign_feed('list'))<>0 then raise exception 'deleted post visible';end if;
 end;
 if jsonb_array_length(public.nexus_discover('search','{"seed":"infinity-fixture"}'))<>2 then raise exception 'unrestricted discovery omitted eligible offline users';end if;
 declare first_page jsonb; cursor_page jsonb; begin first_page:=public.nexus_discover('search','{"seed":"infinity-fixture"}');cursor_page:=public.nexus_discover('search',jsonb_build_object('seed','infinity-fixture','cursor',first_page->0->>'id'));if jsonb_array_length(cursor_page)<>1 or cursor_page->0->>'id' is distinct from first_page->1->>'id' then raise exception 'random cursor unstable';end if;end;
 if jsonb_array_length(public.absolute_geo('cities','{"country":"Brasil","query":"penapolis"}'))<>1 then raise exception 'accent folded city search';end if;
 perform public.absolute_geo('profile_save','{"place_id":"ibge:3537305","visible":true,"revision":0}');
 perform public.absolute_geo('filter_save','{"scope":"discover","country":"Brasil","region":"São Paulo","place_id":"ibge:3537305","radius_km":25,"revision":0}');
 if public.absolute_geo('filter_get','{"scope":"discover"}')->>'country'<>'' then raise exception 'radius must replace exact geography';end if;
 if public.absolute_geo('filter_get','{"scope":"video"}')->>'country'<>'' then raise exception 'cross scope contamination';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.absolute_geo('profile_save','{"place_id":"ibge:3550308","visible":true,"revision":0}');
 perform set_config('request.jwt.claim.sub',a::text,true);
 if jsonb_array_length(public.nexus_discover('search'))<>0 then raise exception 'distance mismatch';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.absolute_geo('profile_save','{"place_id":"fixture:neighbor","visible":true,"revision":1}');
 perform set_config('request.jwt.claim.sub',a::text,true);
 if jsonb_array_length(public.nexus_discover('search'))<>1 then raise exception 'neighboring municipality within radius omitted';end if;
 -- Atomic filters preserve prior base revision if geographic validation fails.
 declare before_bundle jsonb; after_bundle jsonb;
 begin
  before_bundle:=public.ascension_filters('get','{"scope":"discover"}');
  begin
   perform public.ascension_filters('save',jsonb_build_object('scope','discover','base',(before_bundle->'base')||'{"min_age":22}'::jsonb,'geo',(before_bundle->'geo')||'{"revision":999}'::jsonb));
   raise exception 'stale geo revision accepted';
  exception when sqlstate '40001' then null;end;
  after_bundle:=public.ascension_filters('get','{"scope":"discover"}');
  if before_bundle is distinct from after_bundle then raise exception 'partial filter save';end if;
  after_bundle:=public.ascension_filters('save',jsonb_build_object('scope','discover','base',(before_bundle->'base')||'{"min_age":22}'::jsonb,'geo',before_bundle->'geo'));
  if after_bundle->'base'->>'min_age'<>'22' then raise exception 'atomic filter save failed';end if;
  if jsonb_array_length(public.ascension_catalog('cities','{"country":"Brasil","query":"Penápolis"}')->'items')<>1 then raise exception 'accent-folded city search failed';end if;
 end;
 -- Profile-only metadata must never act as filter; geographic and gender filters remain.
 declare bundle jsonb; updated jsonb; criteria jsonb; begin
 bundle:=public.ascension_filters('get','{"scope":"discover"}');
 criteria:=bundle->'extra'||'{"languages":["ja","ko"],"interests":["art"],"language_mode":"all","interest_mode":"all"}'::jsonb;
 updated:=public.ascension_filters('save',bundle||jsonb_build_object('scope','discover','extra',criteria));
 if (updated->'extra'->'languages') is distinct from '[]'::jsonb or (updated->'extra'->'interests') is distinct from '[]'::jsonb then raise exception 'obsolete languages were persisted';end if;
 if jsonb_array_length(public.nexus_discover('search'))<>1 then raise exception 'obsolete language filters affected discovery';end if;
 if (public.ascension_filters('get','{"scope":"text"}')->'extra'->'languages') is distinct from '[]'::jsonb then raise exception 'extra filter scope leak';end if;
 perform public.ascension_filters('save',updated||jsonb_build_object('scope','discover','extra',bundle->'extra'));
 if jsonb_array_length(public.nexus_discover('search'))<>1 then raise exception 'reset advanced criteria failed';end if;
 if has_function_privilege('authenticated','public.diz_account_owned_objects(uuid)','execute') then raise exception 'storage inventory exposed to user';end if;
 end;
 -- Shared live settings: legacy video writes and both bundle aliases see one revision.
 declare shared jsonb; old_discover jsonb; saved jsonb; begin
 old_discover:=public.ascension_filters('get','{"scope":"discover"}');
 shared:=public.ascension_filters('get','{"scope":"live"}');
 saved:=public.ascension_filters('save',shared||jsonb_build_object('scope','live','base',(shared->'base')||'{"max_age":45}'::jsonb,'geo',(shared->'geo')||'{"country":"Brasil","region":"São Paulo","radius_km":null}'::jsonb,'extra',(shared->'extra')||'{"genders":["woman"]}'::jsonb));
 if saved is distinct from public.ascension_filters('get','{"scope":"video"}') or saved is distinct from public.ascension_filters('get','{"scope":"text"}') then raise exception 'live bundle aliases diverged';end if;
 if (public.absolute_video('filter_get')->>'max_age')<>'45' then raise exception 'legacy video age stale';end if;
 if public.ascension_filters('get','{"scope":"discover"}') is distinct from old_discover then raise exception 'shared live overwrote discovery';end if;
 perform public.ascension_filters('save',saved||jsonb_build_object('scope','live','geo',(saved->'geo')||'{"country":"","region":"","place_id":null,"radius_km":null}'::jsonb,'extra',(saved->'extra')||'{"genders":[]}'::jsonb));
 end;
 -- Full public location visibility, not city alone.
 perform set_config('request.jwt.claim.sub',b::text,true);
 x:=public.absolute_geo('profile_get');
 perform public.absolute_geo('profile_save',jsonb_build_object('place_id',x->'place'->>'id','visible',false,'revision',x->>'revision'));
 perform set_config('request.jwt.claim.sub',a::text,true);
 if public.absolute_geo('profile_public',jsonb_build_object('target_id',b)) is distinct from 'null'::jsonb then raise exception 'hidden geographic data exposed';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 x:=public.absolute_geo('profile_get');
 perform public.absolute_geo('profile_save',jsonb_build_object('place_id',x->'place'->>'id','visible',true,'revision',x->>'revision'));
 perform set_config('request.jwt.claim.sub',a::text,true);
 x:=public.absolute_geo('profile_public',jsonb_build_object('target_id',b));
 if x->>'country'<>'Brasil' or x->>'region'<>'São Paulo' or x->>'city'<>'Município vizinho' then raise exception 'incomplete public location';end if;

 x:=public.absolute_video('start');if x->>'state'<>'queued' then raise exception 'video queue';end if;
 x:=public.diz_live('poll');if x->>'state'<>'idle' then raise exception 'video session leaked to text';end if;
 begin perform public.diz_live('start');raise exception 'cross-mode start accepted';exception when sqlstate '55000' then null;end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 x:=public.absolute_video('start');if x->>'state'<>'reserved' then raise exception 'video pair %',x;end if;sid:=(x->>'id')::uuid;
 begin perform public.absolute_video('signal_set',jsonb_build_object('session_id',sid,'description',jsonb_build_object('type','answer','sdp','v=0'||chr(10)||'a=candidate:1 1 UDP 1 192.168.1.2 4000 typ host')));raise exception 'nonrelay accepted';exception when others then if sqlerrm='nonrelay accepted' then raise;end if;end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.absolute_video('signal_set',jsonb_build_object('session_id',sid,'description',jsonb_build_object('type','offer','sdp','v=0'||chr(10)||'a=candidate:1 1 UDP 1 203.0.113.1 4000 typ relay')));
 perform set_config('request.jwt.claim.sub',c::text,true);
 begin perform public.absolute_video('signal_get',jsonb_build_object('session_id',sid));raise exception 'third party signal read';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',b::text,true);
 if public.absolute_video('signal_get',jsonb_build_object('session_id',sid))->>'type'<>'offer' then raise exception 'peer signal missing';end if;
 perform public.absolute_video('signal_set',jsonb_build_object('session_id',sid,'description',jsonb_build_object('type','answer','sdp','v=0'||chr(10)||'a=candidate:2 1 UDP 1 203.0.113.2 4001 typ relay')));
 perform public.absolute_video('ready',jsonb_build_object('session_id',sid));
 perform set_config('request.jwt.claim.sub',a::text,true);
 x:=public.absolute_video('ready',jsonb_build_object('session_id',sid));if x->>'state'<>'active' then raise exception 'two-ready activation';end if; if extract(epoch from ((x->>'ends_at')::timestamptz-(x->>'server_now')::timestamptz))<>180 then raise exception 'live duration not 180 seconds';end if;
 x:=public.absolute_video('continue',jsonb_build_object('session_id',sid));if x->>'state'<>'active' then raise exception 'unilateral continue';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 x:=public.absolute_video('continue',jsonb_build_object('session_id',sid));if x->>'state'<>'continued' then raise exception 'mutual continue';end if;cid:=(x->>'conversation_id')::uuid;
 perform public.absolute_message_extra('read_privacy_save','{"enabled":true}');
 perform set_config('request.jwt.claim.sub',a::text,true);
 x:=public.nexus_messages('send',jsonb_build_object('conversation_id',cid,'body','text','nonce','10000000-0000-4000-8000-000000000010'));seq:=(x->0->>'seq')::bigint;
 perform public.absolute_message_extra('react',jsonb_build_object('conversation_id',cid,'seq',seq,'emoji','👍'));
 x:=public.absolute_message_extra('reserve',jsonb_build_object('conversation_id',cid,'id',item,'mime','image/jpeg','bytes',100));
 insert into storage.objects(bucket_id,name,owner_id,metadata) values('diz-message-media',x->>'path',a::text,'{"mimetype":"image/jpeg","size":100}');
 perform public.absolute_message_extra('commit',jsonb_build_object('conversation_id',cid,'id',item));
 perform set_config('request.jwt.claim.sub',b::text,true);
 x:=public.nexus_messages('read',jsonb_build_object('conversation_id',cid,'mark_read',true));if jsonb_array_length(x)<>2 or x->1->'attachment'->>'mime'<>'image/jpeg' or x->0->'reactions'->0->>'emoji'<>'👍' then raise exception 'media or reaction missing';end if;
 if (select count(*) from storage.objects where bucket_id='diz-message-media')<>1 then raise exception 'authorized attachment access';end if;
 x:=public.nexus_messages('thread_get',jsonb_build_object('conversation_id',cid));if x->>'id'<>cid::text or x->>'partner_id'<>a::text or not (x?'avatar_url') then raise exception 'thread route contract';end if;
 if not exists(select 1 from jsonb_array_elements(public.nexus_social('notifications')) n where n->>'kind'='message' and n->>'subject'=cid::text and n->>'actor_id'=a::text) then raise exception 'notification destination missing';end if;
 perform set_config('request.jwt.claim.sub',c::text,true);
 if (select count(*) from storage.objects where bucket_id='diz-message-media')<>0 then raise exception 'third party media leak';end if;
 if public.nexus_messages('thread_get',jsonb_build_object('conversation_id',cid)) is distinct from 'null'::jsonb then raise exception 'third party thread route leaked';end if;
 begin perform public.absolute_message_extra('status',jsonb_build_object('conversation_id',cid));raise exception 'third party status leak';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claim.sub',a::text,true);
 if public.absolute_message_extra('status',jsonb_build_object('conversation_id',cid))->>'read_seq' is null then raise exception 'read receipts';end if;
 -- CONVERSATION OS: archive is per-user, non-destructive, and separate from requests.
 declare pending_id uuid; rejected_id uuid; created_id uuid; summary jsonb; begin
  perform public.nexus_messages('archive',jsonb_build_object('conversation_id',cid));
  if exists(select 1 from jsonb_array_elements(public.nexus_messages('list','{"archived":false}')) j where j->>'id'=cid::text) then raise exception 'archive leaked to main';end if;
  if not exists(select 1 from jsonb_array_elements(public.nexus_messages('list','{"archived":true}')) j where j->>'id'=cid::text) then raise exception 'archive missing';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  if not exists(select 1 from jsonb_array_elements(public.nexus_messages('list','{"archived":false}')) j where j->>'id'=cid::text) then raise exception 'archive changed other participant';end if;
  if jsonb_array_length(public.nexus_messages('read',jsonb_build_object('conversation_id',cid)))<>2 then raise exception 'archive destroyed history';end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  perform public.nexus_messages('unarchive',jsonb_build_object('conversation_id',cid));
  if not exists(select 1 from jsonb_array_elements(public.nexus_messages('list','{"archived":false}')) j where j->>'id'=cid::text) then raise exception 'unarchive failed';end if;
  -- C requests A; only A can accept, retries resolve the same thread.
  perform set_config('request.jwt.claim.sub',c::text,true);
  perform public.nexus_social('contact',jsonb_build_object('target_id',a));
  summary:=public.nexus_social('request_summary');
  select (j->>'id')::uuid into pending_id from jsonb_array_elements(summary->'rows') j where j->>'recipient'=a::text;
  if pending_id is null or (summary->>'incoming')::int<>0 then raise exception 'outgoing counted as incoming';end if;
  begin perform public.nexus_social('accept',jsonb_build_object('request_id',pending_id));raise exception 'sender accepted own request';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',a::text,true);
  summary:=public.nexus_social('request_summary');
  if (summary->>'incoming')::int<>1 then raise exception 'incoming count incorrect';end if;
  if exists(select 1 from jsonb_array_elements(public.nexus_messages('list')) j where j->>'partner_id'=c::text) then raise exception 'pending request became conversation';end if;
  created_id:=(public.nexus_social('accept',jsonb_build_object('request_id',pending_id))->>'conversation_id')::uuid;
  if created_id is null or (public.nexus_social('accept',jsonb_build_object('request_id',pending_id))->>'conversation_id')::uuid is distinct from created_id then raise exception 'accept retry not idempotent';end if;
  if (public.nexus_social('request_summary')->>'incoming')::int<>0 then raise exception 'accepted request count stale';end if;
  perform set_config('request.jwt.claim.sub',c::text,true);
  if not exists(select 1 from jsonb_array_elements(public.nexus_social('notifications')) j where j->>'kind'='accepted' and j->>'subject'=created_id::text) then raise exception 'accepted notification thread missing';end if;
  perform public.nexus_social('contact',jsonb_build_object('target_id',b));
  select (j->>'id')::uuid into rejected_id from jsonb_array_elements(public.nexus_social('requests')) j where j->>'recipient'=b::text;
  perform public.nexus_social('cancel',jsonb_build_object('request_id',rejected_id));
  perform set_config('request.jwt.claim.sub',b::text,true);
  begin perform public.nexus_social('accept',jsonb_build_object('request_id',rejected_id));raise exception 'cancelled request accepted';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',a::text,true);
 end;
 -- Independent photo model: actual storage metadata fixture, not binary upload.
 perform set_config('request.jwt.claim.sub',a::text,true);
 declare
  avatar_path text:=a::text||'/10000000-0000-4000-8000-000000000051.jpg';
  gallery_path text:=a::text||'/10000000-0000-4000-8000-000000000052.jpg';
  gallery2_path text:=a::text||'/10000000-0000-4000-8000-000000000053.jpg';
  photo_state jsonb;
 begin
  insert into storage.objects(bucket_id,name,owner_id,metadata) values
  ('diz-profile-photos',avatar_path,a::text,'{"mimetype":"image/jpeg","size":100}'),
  ('diz-profile-photos',gallery_path,a::text,'{"mimetype":"image/jpeg","size":100}'),
  ('diz-profile-photos',gallery2_path,a::text,'{"mimetype":"image/jpeg","size":100}');
  perform public.ascension_photos('set',jsonb_build_object('kind','identity','expected_path',null,'path',avatar_path));
  perform public.ascension_photos('set',jsonb_build_object('kind','gallery','slot',1,'expected_path',null,'path',gallery_path));
  perform public.ascension_photos('set',jsonb_build_object('kind','gallery','slot',2,'expected_path',null,'path',gallery2_path));
  begin perform public.ascension_photos('set',jsonb_build_object('kind','gallery','slot',3,'expected_path',null,'path',gallery2_path));raise exception 'third gallery slot allowed';exception when others then if sqlerrm='third gallery slot allowed' then raise;end if;end;
  photo_state:=public.ascension_photos('get');
  if photo_state->>'identity' is distinct from avatar_path or jsonb_array_length(photo_state->'gallery')<>2 then raise exception 'independent photos failed';end if;
  delete from storage.objects where bucket_id='diz-profile-photos' and name=avatar_path;
  if not exists(select 1 from storage.objects where bucket_id='diz-profile-photos' and name=avatar_path) then raise exception 'referenced photo deleted';end if;
  begin perform public.ascension_photos('set',jsonb_build_object('kind','gallery','slot',2,'expected_path',gallery2_path,'path',avatar_path));raise exception 'duplicate cross category reference allowed';exception when others then if sqlerrm='duplicate cross category reference allowed' then raise;end if;end;
  perform public.ascension_photos('swap',jsonb_build_object('kind','gallery','slot',1,'other_slot',2,'expected_path',gallery_path,'expected_other_path',gallery2_path));
  photo_state:=public.ascension_photos('get');
  if photo_state->'gallery'->0->>'path' is distinct from gallery2_path then raise exception 'gallery swap failed';end if;
  begin perform public.ascension_photos('remove',jsonb_build_object('kind','identity','expected_path',null));raise exception 'stale identity removed';exception when sqlstate '40001' then null;end;
  perform public.ascension_photos('remove',jsonb_build_object('kind','identity','expected_path',avatar_path));
  photo_state:=public.ascension_photos('get');
  if photo_state->>'identity' is not null or jsonb_array_length(photo_state->'gallery')<>2 then raise exception 'removing identity changed gallery';end if;
  perform set_config('request.jwt.claim.sub',c::text,true);
  begin perform public.ascension_photos('remove',jsonb_build_object('target_id',a,'kind','gallery','slot',2,'expected_path',gallery_path));raise exception 'unauthorized gallery modification';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',a::text,true);
 end;
 
 -- Presence leases and independent Online Now: intentionally incompatible discovery filter.
 declare lease1 uuid:='10000000-0000-4000-8000-000000000061';lease2 uuid:='10000000-0000-4000-8000-000000000062';pstate jsonb;before_filter jsonb;
 begin
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.god_presence('heartbeat',jsonb_build_object('client_id',lease1));
  perform public.god_presence('heartbeat',jsonb_build_object('client_id',lease2));
  perform set_config('request.jwt.claim.sub',a::text,true);
  before_filter:=public.nexus_discover('get');
  perform public.nexus_discover('save',before_filter||'{"gender":"woman"}'::jsonb);
  if exists(select 1 from jsonb_array_elements(public.nexus_discover('search')) row where row->>'id'=b::text) then raise exception 'personal filter bypassed';end if;
  if not exists(select 1 from jsonb_array_elements(public.nexus_discover('online')) row where row->>'id'=b::text and (row->>'online')::boolean) then raise exception 'online incorrectly uses personalized filters';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  perform public.god_presence('leave',jsonb_build_object('client_id',lease1));
  perform set_config('request.jwt.claim.sub',a::text,true);
  if not (public.god_presence('status',jsonb_build_object('ids',jsonb_build_array(b))) ? b::text) then raise exception 'leaving one client dropped remaining session';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  pstate:=public.nexus_profile('get')->'privacy';
  perform public.nexus_profile('privacy',pstate||'{"show_online":false}'::jsonb);
  perform set_config('request.jwt.claim.sub',a::text,true);
  if public.god_presence('status',jsonb_build_object('ids',jsonb_build_array(b))) ? b::text then raise exception 'hidden presence leaked';end if;
  if exists(select 1 from jsonb_array_elements(public.nexus_discover('online')) row where row->>'id'=b::text) then raise exception 'hidden account in online directory';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  pstate:=public.nexus_profile('get')->'privacy';
  perform public.nexus_profile('privacy',pstate||'{"show_online":true}'::jsonb);
  perform public.god_presence('leave',jsonb_build_object('client_id',lease2));
  perform set_config('request.jwt.claim.sub',a::text,true);
  if public.god_presence('status',jsonb_build_object('ids',jsonb_build_array(b))) ? b::text then raise exception 'last lease still online';end if;
  perform public.nexus_discover('save',before_filter||jsonb_build_object('revision',(public.nexus_discover('get')->>'revision')::int));
 end;
 
 perform public.diz_safety(b,'block');
 perform set_config('request.jwt.claim.sub',b::text,true);
 if (select count(*) from storage.objects where bucket_id='diz-message-media')<>0 then raise exception 'blocked media leak';end if;
 if public.nexus_messages('thread_get',jsonb_build_object('conversation_id',cid)) is distinct from 'null'::jsonb then raise exception 'blocked thread route leaked';end if;
 perform public.god_presence('heartbeat','{"client_id":"10000000-0000-4000-8000-000000000063"}');
 perform set_config('request.jwt.claim.sub',a::text,true);
 if public.god_presence('status',jsonb_build_object('ids',jsonb_build_array(b))) ? b::text then raise exception 'blocked presence leaked';end if;
 raise notice 'PASS: geography, independent filters, video state and relay signaling, mutual consent, attachments metadata/RLS, reactions, read privacy, block and outsider isolation, exact notification and thread routing';
end $test$;
reset role;
select count(*) as private_broadcasts from realtime.messages where private and payload='{}'::jsonb;

-- Separate onboarding account, not part of earlier discovery fixtures.
reset role;
insert into auth.users(id,email_confirmed_at) values('10000000-0000-4000-8000-000000000088',now());
set role authenticated;
do $$begin perform set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000088',true);if jsonb_array_length(public.ascension_catalog('countries'))=0 then raise exception 'pre-onboarding catalog unavailable';end if;perform public.sovereign_onboard('{"name":"New fixture","username":"fixture_onboard","birth":"1999-01-01","discover":{"min_age":18,"max_age":27,"genders":["woman"]},"privacy":{"show_online":false,"allow_unknown":false}}');if (public.ascension_filters('get','{"scope":"discover"}')->'base'->>'max_age')::int<>27 or public.ascension_filters('get','{"scope":"discover"}')->'extra'->'genders' is distinct from '["woman"]'::jsonb then raise exception 'onboarding filter not persisted';end if;end$$;
reset role;
