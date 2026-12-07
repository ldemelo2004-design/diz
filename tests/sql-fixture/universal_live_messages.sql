-- Two synthetic accounts isolated from hosted data. Use existing personalization fixture identities.
insert into auth.users(id,email_confirmed_at) values('10000000-0000-4000-8000-000000000096',now()),('10000000-0000-4000-8000-000000000097',now());
do $test$
declare a uuid:='10000000-0000-4000-8000-000000000096';b uuid:='10000000-0000-4000-8000-000000000097';sid uuid; scope text; base jsonb; result jsonb; n bigint; r bigint; nonce uuid; expected text;
begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.sovereign_onboard('{"name":"Live A","username":"universal_live_a","birth":"1999-01-01"}');
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.sovereign_onboard('{"name":"Live B","username":"universal_live_b","birth":"1999-01-01"}');
 if has_function_privilege('anon','public.universal_live_message(text,jsonb)','execute') then raise exception 'Anonymous access';end if;
 foreach scope in array array['text','video'] loop
  insert into diz_private.live_sessions(a,b,mode,status,started_at,ends_at,a_ready,b_ready) values(a,b,scope,'active',now(),now()+interval '180 seconds',true,true) returning id into sid;
  base:=jsonb_build_object('session_id',sid,'mode',scope);nonce:=gen_random_uuid();
  perform set_config('request.jwt.claim.sub',a::text,true);
  result:=public.universal_live_message('send',base||jsonb_build_object('body','First fixture','nonce',nonce));
  n:=(result->'messages'->0->>'seq')::bigint;
  if n is null then raise exception 'Send failed';end if;
  result:=public.universal_live_message('send',base||jsonb_build_object('body','First fixture','nonce',nonce));
  if jsonb_array_length(result->'messages')<>1 then raise exception 'Duplicate message';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  begin perform public.universal_live_message('edit',base||jsonb_build_object('seq',n,'body','Unauthorized'));raise exception 'Foreign edit accepted';exception when insufficient_privilege then null;end;
  begin perform public.universal_live_message('delete',base||jsonb_build_object('seq',n));raise exception 'Foreign delete accepted';exception when insufficient_privilege then null;end;
  result:=public.universal_live_message('send',base||jsonb_build_object('body','Reply fixture','nonce',gen_random_uuid(),'reply_to',n));
  r:=(result->'messages'->1->>'seq')::bigint;
  if result->'messages'->1->>'reply_body' is distinct from 'First fixture' then raise exception 'Reply missing';end if;
  result:=public.universal_live_message('react',base||jsonb_build_object('seq',n,'emoji','👍'));
  if result->'messages'->0->'reactions'->0->>'emoji' is distinct from '👍' then raise exception 'Reaction missing';end if;
  perform set_config('request.jwt.claim.sub',a::text,true);
  result:=public.universal_live_message('edit',base||jsonb_build_object('seq',n,'body','Edited fixture'));
  if result->'messages'->1->>'reply_body' is distinct from 'Edited fixture' then raise exception 'Reply stale';end if;
  begin perform public.universal_live_message('edit',base||jsonb_build_object('seq',n,'body','Old revision'));raise exception 'Stale edit accepted';exception when serialization_failure then null;end;
  result:=public.universal_live_message('delete',base||jsonb_build_object('seq',n));
  if result->'messages'->0->>'body' is distinct from 'Mensagem apagada' or result->'messages'->1->>'reply_body' is not null or jsonb_array_length(result->'messages'->0->'reactions')<>0 then raise exception 'Deleted content leaked';end if;
  perform set_config('request.jwt.claim.sub',b::text,true);
  result:=diz_private.absolute_live_core(scope,'poll',sid,null,null);
  if result->'messages'->0->>'body' is distinct from 'Mensagem apagada' then raise exception 'Peer sees removed content';end if;
  update diz_private.live_sessions set status='ended',closed_at=now() where id=sid;
  begin perform public.universal_live_message('send',base||jsonb_build_object('body','Expired','nonce',gen_random_uuid()));raise exception 'Ended session accepted';exception when insufficient_privilege then null;end;
 end loop;
end$test$;
