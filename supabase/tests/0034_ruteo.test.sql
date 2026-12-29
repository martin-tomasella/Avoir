begin;
\ir fixtures.sql
insert into control_point (id, company_id, name, geom) values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000a', 'Kiosco', 'POINT(-58.4 -34.6)');
insert into client (id, company_id, name, control_point_id) values ('00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-00000000000a', 'Kiosco', '00000000-0000-0000-0000-0000000000f1');
insert into visit (company_id, client_id, asset_id, scheduled_at, window_from, window_to) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-0000000000aa', '2027-01-05 23:30-03', '09:00', '11:30'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ca', null, '2027-01-05 10:00-03', null, null),
  ('00000000-0000-0000-0000-00000000000b', null, '00000000-0000-0000-0000-0000000000bb', '2027-01-05 10:00-03', null, null);
do $$ begin begin insert into visit (company_id, scheduled_at, window_from, window_to) values ('00000000-0000-0000-0000-00000000000a', now(), '12:00', '09:00'); assert false;
  exception when check_violation then null; end; end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ declare j jsonb; begin
  j := route_stops('2027-01-05', array['00000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000bb']::uuid[]);
  assert jsonb_array_length(j) = 1 and j->0->>'window_to' = '11:30' and (j->0->>'lat')::numeric = -34.6, 'solo su empresa, día local: ' || j;
  assert jsonb_array_length(route_stops('2027-01-05', '{00000000-0000-0000-0000-0000000000aa}', true)) = 2;
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
do $$ begin begin perform route_stops('2027-01-05', '{}'); assert false; exception when insufficient_privilege then null; end; end $$;
reset role;
rollback;
