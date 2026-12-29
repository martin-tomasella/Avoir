-- Aislamiento entre empresas (regla de merge, 29/12/2026): ninguna tabla con company_id queda sin RLS,
-- un usuario de la empresa A no ve filas de otra empresa y anon no ve filas de ninguna.
begin;
\ir fixtures.sql

do $$ declare t text; begin
  for t in select c.relname from pg_class c
      join pg_attribute a on a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped
     where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity loop
    raise exception 'la tabla % tiene company_id y no tiene RLS', t;
  end loop;
end $$;

-- Cada tabla con company_id que la API deja leer.
create function pg_temp.fuga(p_rol text, p_empresa uuid) returns text language plpgsql as $$
declare t text; n bigint; r text := '';
begin
  for t in select c.relname from pg_class c
      join pg_attribute a on a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped
     where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v') and has_table_privilege(p_rol, c.oid, 'select') loop
    execute format('select count(*) from public.%I where company_id is distinct from %L', t, p_empresa) into n;
    if n > 0 then r := r || format('%s (%s) ', t, n); end if;
  end loop;
  return nullif(r, '');
end $$;
grant execute on function pg_temp.fuga(text, uuid) to authenticated, anon;

select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ declare f text := pg_temp.fuga('authenticated', '00000000-0000-0000-0000-00000000000a');
begin assert f is null, 'el admin de A ve filas de otra empresa en: ' || f; end $$;

select pg_temp.login('00000000-0000-0000-0000-0000000000b2');
do $$ declare f text := pg_temp.fuga('authenticated', '00000000-0000-0000-0000-00000000000b');
begin assert f is null, 'el agente de B ve filas de otra empresa en: ' || f; end $$;

reset role;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
do $$ declare f text := pg_temp.fuga('anon', null);
begin assert f is null, 'anon ve filas de empresas en: ' || f; end $$;

rollback;
