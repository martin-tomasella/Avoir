-- Dos empresas (A y B) con un administrador y un agente cada una. Lo cargan las pruebas con \ir fixtures.sql.
create function pg_temp.login(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true) $$;
grant execute on function pg_temp.login(uuid) to public;  -- desde 0042 una función nueva nace sin permisos
insert into auth.users (id) select ('00000000-0000-0000-0000-0000000000' || x)::uuid from unnest(array['a1','a2','b1','b2']) x;
insert into company (id, name) values ('00000000-0000-0000-0000-00000000000a', 'Empresa A'), ('00000000-0000-0000-0000-00000000000b', 'Empresa B');
insert into app_user (id, company_id, full_name, role) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a', 'Admin A', 'admin'),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-00000000000a', 'Agente A', 'agent'),
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000000b', 'Admin B', 'admin'),
  ('00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-00000000000b', 'Agente B', 'agent');
insert into asset (id, company_id, alias, person_name) values
  ('00000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-00000000000a', 'A-1', 'Ana Gómez'),
  ('00000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-00000000000b', 'B-1', 'Beto Díaz');
insert into device (id, company_id, kind, identifier, user_id, asset_id, active) values
  ('00000000-0000-0000-0000-0000000000da', '00000000-0000-0000-0000-00000000000a', 'app', 'install-a', '00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000aa', true),
  ('00000000-0000-0000-0000-0000000000db', '00000000-0000-0000-0000-00000000000b', 'app', 'install-b', '00000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-0000000000bb', true);
