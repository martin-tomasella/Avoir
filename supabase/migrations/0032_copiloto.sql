-- 0032 — AV-06 Copiloto: datos de la empresa sin saltos de GPS y resumen diario de las 8:00 por NC-01.

-- Resumen por activo. Descarta el punto cuando llegar hasta él y seguir viaje exige una aceleración imposible
-- (> 4,5 m/s²): es una posición que llegó tarde, no velocidad real. Con velocidad inicial v0 y final v1, recorrer d en
-- T segundos exige al menos 4·|d − T·(v0+v1)/2| / T². Solo mira tramos a más de 80 km/h, para no confundir ruido de metros; sin velocidad vecina se asume el caso favorable.
create or replace function private.resumen_activos(p_company uuid, p_desde timestamptz, p_hasta timestamptz)
returns table(asset_id uuid, activo text, posiciones bigint, km numeric, vel_max real, vel_prom_en_mov numeric,
              ultimo_reporte timestamptz, eventos jsonb, alarmas_abiertas bigint, descartadas bigint)
language sql stable security definer set search_path = '' as $$
  with p as (
    select x.asset_id, x.ts, x.geom, x.speed,
           extract(epoch from x.ts - lag(x.ts) over w) t, public.st_distance(x.geom, lag(x.geom) over w) d,
           lag(x.speed) over w / 3.6 v0, lead(x.speed) over w / 3.6 v1
      from public.position x
     where x.company_id = p_company and x.ts >= p_desde and x.ts < p_hasta and x.asset_id is not null
    window w as (partition by x.asset_id order by x.ts)
  ), f as (
    select p.*, coalesce(p.t > 0 and p.d / p.t * 3.6 > 80 and 4 * abs(p.d - p.t * (coalesce(p.v0, p.d / p.t) + coalesce(p.v1, p.d / p.t)) / 2) / (p.t * p.t) > 4.5, false) salto from p
  ), ok as (
    select f.asset_id, f.ts, f.speed, public.st_distance(f.geom, lag(f.geom) over (partition by f.asset_id order by f.ts)) d
      from f where not f.salto
  ), r as (
    select ok.asset_id, count(*) n, sum(ok.d) filter (where ok.d >= 15) / 1000.0 km,   -- < 15 m: ruido con el equipo quieto
           max(ok.speed) vmax, avg(ok.speed) filter (where ok.speed > 5) vprom, max(ok.ts) ult
      from ok group by 1
  )
  select a.id, coalesce(a.person_name, a.alias), coalesce(r.n, 0), round(coalesce(r.km, 0)::numeric, 1), r.vmax, round(r.vprom::numeric, 1), r.ult,
         coalesce((select jsonb_object_agg(ev.type, ev.n) from (select e.type, count(*) n from public.event e
                    where e.asset_id = a.id and e.ts >= p_desde and e.ts < p_hasta group by 1) ev), '{}'),
         (select count(*) from public.alarm al where al.asset_id = a.id and al.closed_at is null),
         (select count(*) from f where f.asset_id = a.id and f.salto)
    from public.asset a left join r on r.asset_id = a.id
   where a.company_id = p_company and a.active
$$;

-- Empresa del usuario si su rol puede mirar la operación completa (el agente de campo no).
create or replace function private.my_company_ops() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  if public.current_user_role() in ('admin', 'subadmin', 'operator') then return public.current_company_id(); end if;
  raise exception 'forbidden' using errcode = '42501';
end $$;

-- Misma forma que la v1, ya sin saltos.
create or replace function public.flota_resumen(p_desde timestamptz, p_hasta timestamptz)
returns table(asset_id uuid, activo text, posiciones bigint, km numeric, vel_max real, vel_prom_en_mov numeric,
              ultimo_reporte timestamptz, eventos jsonb, alarmas_abiertas bigint)
language sql stable security definer set search_path = '' as $$
  select r.asset_id, r.activo, r.posiciones, r.km, r.vel_max, r.vel_prom_en_mov, r.ultimo_reporte, r.eventos, r.alarmas_abiertas
    from private.resumen_activos(private.my_company_ops(), p_desde, p_hasta) r
$$;

-- Todo lo que el copiloto puede mirar de un período, en un JSON. Fechas en hora local de la empresa.
create or replace function private.copiloto_datos(p_company uuid, p_desde timestamptz, p_hasta timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  with z as (select coalesce(timezone, 'America/Argentina/Buenos_Aires') tz from public.company where id = p_company),
  v as (select v.*, c.name cliente, coalesce(a.person_name, a.alias) persona from public.visit v
          left join public.client c on c.id = v.client_id left join public.asset a on a.id = v.asset_id
         where v.company_id = p_company and v.scheduled_at >= p_desde and v.scheduled_at < p_hasta),
  t as (select t.*, coalesce(a.person_name, a.alias) persona from public.task t left join public.asset a on a.id = t.asset_id
         where t.company_id = p_company and coalesce(t.scheduled_at, t.created_at) >= p_desde and coalesce(t.scheduled_at, t.created_at) < p_hasta),
  al as (select al.*, coalesce(a.person_name, a.alias) persona from public.alarm al left join public.asset a on a.id = al.asset_id
          where al.company_id = p_company and al.event_ts >= p_desde and al.event_ts < p_hasta),
  j as (select coalesce(a.person_name, a.alias) persona, (e.ts at time zone z.tz)::date dia,
               min(e.ts) filter (where e.type = 'shift_start') ini, max(e.ts) filter (where e.type = 'shift_end') fin
          from z, public.event e join public.asset a on a.id = e.asset_id
         where e.company_id = p_company and e.type in ('shift_start', 'shift_end') and e.ts >= p_desde and e.ts < p_hasta group by 1, 2)
  select jsonb_build_object(
    'activos', (select coalesce(jsonb_agg(jsonb_build_object('nombre', r.activo, 'km', r.km, 'vel_max_kmh', r.vel_max,
        'ultimo_reporte', to_char(r.ultimo_reporte at time zone z.tz, 'DD/MM HH24:MI'), 'saltos_gps_descartados', r.descartadas) order by r.km desc), '[]')
        from private.resumen_activos(p_company, p_desde, p_hasta) r),
    'visitas', jsonb_build_object('planificadas', (select count(*) from v), 'realizadas', (select count(*) from v where status = 'done'),
      'sin_cerrar', (select coalesce(jsonb_agg(x), '[]') from (select jsonb_build_object('cliente', cliente, 'persona', persona, 'estado', status,
          'hora', to_char(scheduled_at at time zone z.tz, 'DD/MM HH24:MI')) x from v where status in ('scheduled', 'in_progress') order by scheduled_at limit 60) y)),
    'tareas', jsonb_build_object('total', (select count(*) from t), 'terminadas', (select count(*) from t where status = 'done'),
      'abiertas', (select coalesce(jsonb_agg(x), '[]') from (select jsonb_build_object('titulo', title, 'persona', persona, 'estado', status,
          'prioridad', priority) x from t where status in ('pending', 'assigned', 'in_progress') order by created_at limit 60) y)),
    'alarmas', jsonb_build_object('total', (select count(*) from al), 'sin_cerrar', (select count(*) from al where status <> 'closed'),
      'por_tipo', (select coalesce(jsonb_object_agg(type, n), '{}') from (select type, count(*) n from al group by 1) x),
      'detalle', (select coalesce(jsonb_agg(x), '[]') from (select jsonb_build_object('tipo', type, 'persona', persona, 'estado', status,
          'hora', to_char(event_ts at time zone z.tz, 'DD/MM HH24:MI')) x from al order by event_ts desc limit 60) y)),
    'jornadas', (select coalesce(jsonb_agg(x), '[]') from (select jsonb_build_object('persona', persona, 'dia', to_char(dia, 'DD/MM'),
        'inicio', to_char(ini at time zone z.tz, 'HH24:MI'), 'fin', to_char(fin at time zone z.tz, 'HH24:MI'),
        'horas', round(extract(epoch from fin - ini) / 3600, 1)) x from j order by dia, persona limit 200) y),
    'formularios', (select count(*) from public.form_submission f where f.company_id = p_company and f.ts >= p_desde and f.ts < p_hasta))
  from z
$$;

create or replace function public.copiloto_datos(p_desde timestamptz, p_hasta timestamptz) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_desde >= p_hasta or p_hasta - p_desde > interval '93 days' then raise exception 'El período tiene que ser de hasta 3 meses.' using errcode = '22023'; end if;
  return private.copiloto_datos(private.my_company_ops(), p_desde, p_hasta);
end $$;

-- Resumen de ayer, a las 8:00 de cada empresa. Corre cada hora; la clave por día evita repetirlo.
create or replace function private.resumen_diario() returns int
language plpgsql security definer set search_path = '' as $$
declare c record; d jsonb; hoy timestamptz; top jsonb; n int := 0;
begin
  for c in select id, coalesce(timezone, 'America/Argentina/Buenos_Aires') tz from public.company co where co.active
             and exists (select 1 from public.contactos_aviso ca where ca.company_id = co.id and ca.activo) loop
    begin
      continue when extract(hour from now() at time zone c.tz) <> 8;
      hoy := date_trunc('day', now() at time zone c.tz) at time zone c.tz;
      continue when exists (select 1 from public.notification where company_id = c.id and clave = 'resumen:' || to_char(hoy at time zone c.tz, 'YYYY-MM-DD'));
      d := private.copiloto_datos(c.id, hoy - interval '1 day', hoy);
      top := d->'activos'->0;
      n := n + private.notify(c.id, 'reporte', 2, 'Resumen de ayer ' || to_char((hoy - interval '1 day') at time zone c.tz, 'DD/MM'),
        concat_ws(' · ',
          format('%s km en total', (select coalesce(sum((x->>'km')::numeric), 0) from jsonb_array_elements(d->'activos') x)),
          case when (top->>'km')::numeric > 0 then format('más km: %s (%s)', top->>'nombre', top->>'km') end,
          format('%s jornadas', jsonb_array_length(d->'jornadas')),
          format('visitas %s de %s', d->'visitas'->>'realizadas', d->'visitas'->>'planificadas'),
          format('%s alarmas (%s sin cerrar)', d->'alarmas'->>'total', d->'alarmas'->>'sin_cerrar')),
        'resumen:' || to_char(hoy at time zone c.tz, 'YYYY-MM-DD'), 'https://avoir-seven.vercel.app/#/copiloto');
    exception when others then raise warning 'resumen_diario %: %', c.id, sqlerrm; -- una empresa no frena a las demás
    end;
  end loop;
  return n;
end $$;

revoke execute on function private.resumen_activos(uuid, timestamptz, timestamptz), private.my_company_ops(),
  private.copiloto_datos(uuid, timestamptz, timestamptz), private.resumen_diario(),
  public.flota_resumen(timestamptz, timestamptz), public.copiloto_datos(timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.flota_resumen(timestamptz, timestamptz), public.copiloto_datos(timestamptz, timestamptz) to authenticated;
select cron.schedule('resumen-diario', '0 * * * *', 'select private.resumen_diario()');
