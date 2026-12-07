-- Current room contract, executed after all historical fixtures and personalization.
-- No calls to hosted accounts, storage or services.
do $check$
begin
 if has_function_privilege('anon','public.geo_rooms(text,jsonb)','execute') then raise exception 'Anonymous room RPC allowed'; end if;
 if not has_function_privilege('authenticated','public.geo_rooms(text,jsonb)','execute') then raise exception 'Room RPC unavailable';end if;
 if has_function_privilege('authenticated','public.sovereign_feed(text,jsonb)','execute') or has_function_privilege('authenticated','public.sovereign_assets(text,jsonb)','execute') then raise exception 'Retired feed write path still callable';end if;
 if has_table_privilege('authenticated','diz_private.geo_room_messages','select,insert,update,delete') then raise exception 'Direct room table privilege';end if;
end$check$;
set role authenticated;
do $test$
declare a uuid:='10000000-0000-4000-8000-000000000091'; b uuid:='10000000-0000-4000-8000-000000000092';
 room jsonb:='{"level":"city","place_id":"ibge:3537305"}'; otherroom jsonb:='{"level":"city","place_id":"ibge:3550308"}';
 payload jsonb; mid bigint; k text; reply bigint; v jsonb;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 payload:=room||'{"body":"Fixture room message","nonce":"10000000-0000-4000-8000-000000000191"}';
 begin perform public.geo_rooms('send',payload);raise exception 'Send without join accepted';exception when raise_exception then if sqlerrm<>'Join room first' then raise;end if;end;
 k:=public.geo_rooms('join',room)->>'key';
 if not diz_private.geo_room_channel_allowed('diz:room:'||k) then raise exception 'Valid channel denied';end if;
 mid:=(public.geo_rooms('send',payload)->>'id')::bigint;
 if mid is distinct from (public.geo_rooms('send',payload)->>'id')::bigint then raise exception 'Nonce retry duplicated';end if;
 begin perform public.geo_rooms('send',room||'{"body":"Second","nonce":"10000000-0000-4000-8000-000000000192"}');raise exception 'Rate guard missing';exception when raise_exception then if sqlerrm<>'Rate limited' then raise;end if;end;
 perform public.geo_rooms('edit',room||jsonb_build_object('id',mid,'body','Edited fixture'));
 if public.geo_rooms('list',room)->'messages'->0->>'body' is distinct from 'Edited fixture' then raise exception 'Edit not persisted';end if;
 if jsonb_array_length(public.geo_rooms('list',otherroom)->'messages')<>0 then raise exception 'Cross room leak';end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 if diz_private.geo_room_channel_allowed('diz:room:'||k) then raise exception 'Channel without join allowed';end if;
 perform public.geo_rooms('join',room);
 if (public.geo_rooms('list',room)->>'online')::int<>2 then raise exception 'Presence incorrect';end if;
 begin perform public.geo_rooms('edit',room||jsonb_build_object('id',mid,'body','Unauthorized'));raise exception 'Foreign edit accepted';exception when insufficient_privilege then null;end;
 begin perform public.geo_rooms('delete',room||jsonb_build_object('id',mid));raise exception 'Foreign delete accepted';exception when insufficient_privilege then null;end;
 reply:=(public.geo_rooms('send',room||jsonb_build_object('body','Fixture reply','nonce','10000000-0000-4000-8000-000000000193','reply_to',mid))->>'id')::bigint;
 if not exists(select 1 from jsonb_array_elements(public.geo_rooms('list',room)->'messages') m where (m->>'id')::bigint=reply and m->>'reply_body'='Edited fixture') then raise exception 'Reply target missing';end if;
 perform public.geo_rooms('report',room||jsonb_build_object('id',mid,'reason','Fixture report'));
 perform public.diz_safety(a,'block');
 if exists(select 1 from jsonb_array_elements(public.geo_rooms('list',room)->'messages') m where m->>'author'=a::text or m->>'reply_body'='Edited fixture') then raise exception 'Blocked message or reply leaked';end if;
 perform public.geo_rooms('leave',room);
 if diz_private.geo_room_channel_allowed('diz:room:'||k) then raise exception 'Left channel remains authorized';end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.geo_rooms('delete',room||jsonb_build_object('id',mid));
 if exists(select 1 from jsonb_array_elements(public.geo_rooms('list',room)->'messages') m where (m->>'id')::bigint=mid) then raise exception 'Delete not persisted';end if;
end$test$;
reset role;
-- Seed only disposable fixture data to exercise exact production cleanup command.
insert into diz_private.geo_room_messages(room_key,author,nonce,body,created_at)
values('fixture-expiry','10000000-0000-4000-8000-000000000091','10000000-0000-4000-8000-000000000194','expired fixture',now()-interval '25 hours'),
('fixture-expiry','10000000-0000-4000-8000-000000000091','10000000-0000-4000-8000-000000000195','fresh fixture',now());
update diz_private.geo_room_presence set expires_at=now()-interval '1 minute' where user_id='10000000-0000-4000-8000-000000000091';
