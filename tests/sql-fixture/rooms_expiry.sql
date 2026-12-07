do $test$
begin
 if exists(select 1 from diz_private.geo_room_messages where nonce='10000000-0000-4000-8000-000000000194') then raise exception 'Expired message survived';end if;
 if not exists(select 1 from diz_private.geo_room_messages where nonce='10000000-0000-4000-8000-000000000195') then raise exception 'Fresh message lost';end if;
 if exists(select 1 from diz_private.geo_room_presence where expires_at<now()) then raise exception 'Expired room presence survived';end if;
 if not exists(select 1 from diz_private.reports where reporter='10000000-0000-4000-8000-000000000092' and target='10000000-0000-4000-8000-000000000091' and detail like '%Fixture report%') then raise exception 'Room report evidence not persisted';end if;
end$test$;
