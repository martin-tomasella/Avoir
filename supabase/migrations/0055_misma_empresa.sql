-- 0055 — Lo que un usuario carga solo puede apuntar a personas, clientes, grupos, etc. de la misma empresa.
-- RLS controla la empresa de la fila; esto controla la de las filas a las que apunta.
-- Argumentos del trigger: columna, tabla, columna, tabla… Una columna uuid[] se controla elemento por elemento.
create function private.misma_empresa() returns trigger
language plpgsql security definer set search_path = '' as $$
declare n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) end; v jsonb; mal boolean;
begin
  for i in 0 .. tg_nargs - 1 by 2 loop
    v := n -> tg_argv[i];
    continue when v is null or v = 'null' or (v = o -> tg_argv[i] and n -> 'company_id' = o -> 'company_id');
    if jsonb_typeof(v) <> 'array' then v := jsonb_build_array(v); end if;
    execute format('select exists (select 1 from public.%I r where r.id in (select x::uuid from jsonb_array_elements_text($1) x) and r.company_id is distinct from $2)', tg_argv[i + 1])
      into mal using v, (n ->> 'company_id')::uuid;
    if mal then raise exception 'forbidden: % de otra empresa', tg_argv[i] using errcode = '42501'; end if;
  end loop;
  return new;
end $$;
revoke execute on function private.misma_empresa() from public, anon, authenticated;

-- Un trigger por tabla que los usuarios escriben, armado con sus claves foráneas. Quedan afuera las que apuntan a
-- app_user: dicen quién hizo algo, y un super_admin no tiene empresa. También alarm (un pánico no se frena por nada) y
-- device (ya tiene device_guard y se actualiza en cada envío).
do $$ declare r record; begin
  for r in
    select c.conrelid::regclass t, string_agg(format('%L, %L', a.attname, f.relname), ', ' order by a.attname) args
      from pg_constraint c
      join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
      join pg_class f on f.oid = c.confrelid
      join pg_class t on t.oid = c.conrelid
     where c.contype = 'f' and t.relnamespace = 'public'::regnamespace and f.relname not in ('company', 'app_user')
       and t.relname not in ('alarm', 'device')
       and exists (select 1 from pg_attribute x where x.attrelid = c.conrelid and x.attname = 'company_id' and not x.attisdropped)
       and exists (select 1 from pg_attribute x where x.attrelid = c.confrelid and x.attname = 'company_id' and not x.attisdropped)
       and exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname
                      and p.permissive = 'PERMISSIVE' and p.cmd in ('ALL', 'INSERT', 'UPDATE'))
     group by 1
  loop
    execute format('create trigger misma_empresa before insert or update on %s for each row execute function private.misma_empresa(%s)', r.t,
                   r.args || case when r.t = 'public.patrol'::regclass then ', ''points'', ''control_point''' else '' end);
  end loop;
end $$;

-- pg_cron guarda cada corrida para siempre (unas 9.000 por día).
select cron.schedule('limpieza-cron', '50 6 * * *', $$delete from cron.job_run_details where start_time < now() - interval '14 days'$$);

-- Misma regla, evaluada una vez por consulta y no una vez por fila.
alter policy app_user_sel on public.app_user using ((select public.is_super_admin()) or company_id = (select public.current_company_id()) or id = (select auth.uid()));
