-- 0035 — AV-02: guardar o publicar de una vez las rutas del día de varias personas (asigna las visitas que se repartieron).
-- p_routes: [{asset_id, km, minutes, polyline, visits: [{id, eta}]}] en orden.
create or replace function public.routes_save(p_day date, p_routes jsonb, p_publish boolean) returns int
language plpgsql security definer set search_path = '' as $$
declare c uuid := private.my_company_ops(); r jsonb; rp uuid; n int; total int := 0; ids uuid[];
begin
  if jsonb_typeof(p_routes) <> 'array' or jsonb_array_length(p_routes) > 20 then raise exception 'rutas inválidas' using errcode = '22023'; end if;
  for r in select * from jsonb_array_elements(p_routes) loop
    if not exists (select 1 from public.asset where id = (r->>'asset_id')::uuid and company_id = c and active) then
      raise exception 'forbidden' using errcode = '42501';
    end if;
    insert into public.route_plan (company_id, asset_id, day, km, minutes, polyline, published_at)
    values (c, (r->>'asset_id')::uuid, p_day, (r->>'km')::numeric, (r->>'minutes')::int, r->>'polyline', case when p_publish then now() end)
    on conflict (asset_id, day) do update set km = excluded.km, minutes = excluded.minutes, polyline = excluded.polyline,
      published_at = coalesce(excluded.published_at, public.route_plan.published_at)
    returning id into rp;
    select coalesce(array_agg((x->>'id')::uuid), '{}') into ids from jsonb_array_elements(r->'visits') x;
    update public.visit v set asset_id = (r->>'asset_id')::uuid, route_order = o.n, eta = (o.x->>'eta')::timestamptz, route_plan_id = rp
      from jsonb_array_elements(r->'visits') with ordinality o(x, n)
     where v.id = (o.x->>'id')::uuid and v.company_id = c and v.status in ('scheduled', 'in_progress');
    get diagnostics n = row_count;
    -- Si una visita se cerró o canceló mientras se planificaba, se avisa en lugar de publicar a medias.
    if n <> cardinality(ids) then raise exception 'Alguna visita cambió mientras planificabas. Volvé a calcular la ruta.' using errcode = '55000'; end if;
    update public.visit set route_order = null, eta = null, route_plan_id = null where route_plan_id = rp and not (id = any (ids)) and status = 'scheduled';
    total := total + n;
  end loop;
  return total;
end $$;
revoke execute on function public.routes_save(date, jsonb, boolean) from public, anon;
grant execute on function public.routes_save(date, jsonb, boolean) to authenticated;
