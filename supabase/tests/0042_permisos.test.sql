begin;
\ir fixtures.sql
insert into visit (id, company_id, asset_id, scheduled_at) values ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000aa', now());
-- Anónimo: solo las cuatro funciones públicas y ninguna tabla.
do $$ declare f text; n int; begin
  select string_agg(p.proname, ',' order by p.proname) into f from pg_proc p
   where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  assert f = 'public_branding,public_rate,public_tracking,public_visit_survey', 'anon ejecuta: ' || f;
  select count(*) into n from pg_class t where t.relnamespace = 'public'::regnamespace and t.relkind = 'r'
     and t.relname <> 'spatial_ref_sys' and has_table_privilege('anon', t.oid, 'select,insert,update,delete');
  assert n = 0, 'anon llega a tablas';
end $$;
-- Activo, después desactivado, después empresa inactiva, después sin perfil.
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ begin
  assert (select count(*) from device) = 1 and visit_share_create('00000000-0000-0000-0000-000000000e01') is not null;
  perform api_key_create('prueba');
end $$;
reset role;
create function pg_temp.cerrado(p_caso text) returns void language plpgsql as $$ begin
  assert (select count(*) from device) + (select count(*) from asset) + (select count(*) from visit) = 0, p_caso || ' lee';
  begin perform visit_share_create('00000000-0000-0000-0000-000000000e01'); assert false, p_caso || ' comparte'; exception when insufficient_privilege then null; end;
  begin perform api_key_create('prueba'); assert false, p_caso || ' crea claves'; exception when insufficient_privilege then null; end;
  begin perform webhook_create('https://x.com/a', '{alarm.created}'); assert false, p_caso || ' crea webhooks'; exception when insufficient_privilege then null; end;
  begin perform company_branding_set('{}'); assert false, p_caso || ' cambia la marca'; exception when insufficient_privilege then null; end;
  begin perform copiloto_datos(now() - interval '1 day', now()); assert false, p_caso || ' usa el copiloto'; exception when insufficient_privilege then null; end;
end $$;
grant execute on function pg_temp.cerrado(text) to public;
update app_user set active = false where id = '00000000-0000-0000-0000-0000000000a1';
set local role authenticated; select pg_temp.cerrado('desactivado'); reset role;
update app_user set active = true;
update company set active = false where id = '00000000-0000-0000-0000-00000000000a';
set local role authenticated;
do $$ begin assert (select count(*) from device) = 0, 'empresa inactiva lee'; end $$;
reset role;
select pg_temp.login(gen_random_uuid());
set local role authenticated; select pg_temp.cerrado('sin perfil'); reset role;
rollback;
