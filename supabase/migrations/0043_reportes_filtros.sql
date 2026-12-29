-- 0043 — AV-07: el reporte programado puede ser de una persona o de un grupo.
-- Si se borra la persona o el grupo se borra la programación: con "set null" pasaría a mandar los datos de toda la empresa.
alter table public.report_schedule
  add column asset_id uuid references public.asset on delete cascade,
  add column group_id uuid references public."group" on delete cascade,
  add constraint report_schedule_un_filtro check (asset_id is null or group_id is null);

drop function public.report_rows(uuid, text, timestamptz, timestamptz);
drop function public.report_km(uuid, timestamptz, timestamptz);

-- p_assets: null = toda la empresa; lista vacía (grupo sin gente) = ninguna fila.
create or replace function public.report_rows(p_company uuid, p_kind text, p_from timestamptz, p_to timestamptz, p_assets uuid[] default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare tz text := (select coalesce(timezone, 'America/Argentina/Buenos_Aires') from public.company where id = p_company);
  f text := 'DD/MM/YYYY HH24:MI';
begin
  return coalesce(case p_kind
  when 'visits' then (select jsonb_agg(jsonb_build_object('Fecha', to_char(v.scheduled_at at time zone tz, f), 'Cliente', c.name,
      'Agente', coalesce(a.person_name, a.alias), 'Estado', v.status, 'Llegada', to_char(v.checkin_at at time zone tz, f),
      'Salida', to_char(v.checkout_at at time zone tz, f), 'Notas', v.notes) order by v.scheduled_at)
      from public.visit v left join public.client c on c.id = v.client_id left join public.asset a on a.id = v.asset_id
     where v.company_id = p_company and v.scheduled_at >= p_from and v.scheduled_at < p_to and (p_assets is null or v.asset_id = any (p_assets)))
  when 'tasks' then (select jsonb_agg(jsonb_build_object('Número', t.number, 'Título', t.title, 'Estado', t.status,
      'Prioridad', t.priority, 'Agente', coalesce(a.person_name, a.alias), 'Creada', to_char(t.created_at at time zone tz, f),
      'Terminada', to_char(t.finished_at at time zone tz, f)) order by t.created_at)
      from public.task t left join public.asset a on a.id = t.asset_id
     where t.company_id = p_company and t.created_at >= p_from and t.created_at < p_to and (p_assets is null or t.asset_id = any (p_assets)))
  when 'alarms' then (select jsonb_agg(jsonb_build_object('Tipo', al.type, 'Detalle', al.description,
      'Agente', coalesce(a.person_name, a.alias), 'Fecha', to_char(al.event_ts at time zone tz, f), 'Estado', al.status,
      'Cerrada', to_char(al.closed_at at time zone tz, f), 'Repeticiones', al.hits) order by al.event_ts)
      from public.alarm al left join public.asset a on a.id = al.asset_id
     where al.company_id = p_company and al.event_ts >= p_from and al.event_ts < p_to and (p_assets is null or al.asset_id = any (p_assets)))
  when 'forms' then (select jsonb_agg(jsonb_build_object('Formulario', ft.name, 'Agente', coalesce(a.person_name, a.alias),
      'Cliente', c.name, 'Fecha', to_char(fs.ts at time zone tz, f), 'Datos', fs.data::text,
      'Íntegro', case when fs.hash = private.form_hash(fs) then 'Sí' else 'NO' end) order by fs.ts)
      from public.form_submission fs left join public.form_template ft on ft.id = fs.template_id
      left join public.asset a on a.id = fs.asset_id left join public.client c on c.id = fs.client_id
     where fs.company_id = p_company and fs.ts >= p_from and fs.ts < p_to and (p_assets is null or fs.asset_id = any (p_assets)))
  when 'patrols' then (select jsonb_agg(jsonb_build_object('Ronda', p.name, 'Agente', coalesce(a.person_name, a.alias),
      'Inicio', to_char(r.started_at at time zone tz, f), 'Fin', to_char(r.finished_at at time zone tz, f), 'Estado', r.status,
      'Puntos marcados', (select count(*) from public.patrol_check pc where pc.run_id = r.id), 'Puntos totales', cardinality(p.points))
      order by r.started_at)
      from public.patrol_run r join public.patrol p on p.id = r.patrol_id left join public.asset a on a.id = r.asset_id
     where r.company_id = p_company and r.started_at >= p_from and r.started_at < p_to and (p_assets is null or r.asset_id = any (p_assets)))
  when 'workday' then (select jsonb_agg(jsonb_build_object('Agente', x.who, 'Día', to_char(x.d, 'DD/MM/YYYY'),
      'Inicio', to_char(x.ini at time zone tz, 'HH24:MI'), 'Fin', to_char(x.fin at time zone tz, 'HH24:MI'),
      'Horas', round(extract(epoch from (x.fin - x.ini)) / 3600, 2)) order by x.d, x.who)
      from (select coalesce(a.person_name, a.alias) who, (e.ts at time zone tz)::date d,
                   min(e.ts) filter (where e.type = 'shift_start') ini, max(e.ts) filter (where e.type = 'shift_end') fin
              from public.event e join public.asset a on a.id = e.asset_id
             where e.company_id = p_company and e.type in ('shift_start', 'shift_end') and e.ts >= p_from and e.ts < p_to and (p_assets is null or e.asset_id = any (p_assets))
             group by 1, 2) x)
  end, '[]');
end $$;

create or replace function public.report_km(p_company uuid, p_from timestamptz, p_to timestamptz, p_assets uuid[] default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('Persona', r.activo, 'Km', r.km, 'Vel. máx. (km/h)', round(r.vel_max::numeric),
           'Vel. promedio en movimiento', r.vel_prom_en_mov, 'Posiciones', r.posiciones,
           'Último reporte', to_char(r.ultimo_reporte at time zone (select timezone from public.company where id = p_company), 'DD/MM/YYYY HH24:MI')) order by r.km desc), '[]')
    from private.resumen_activos(p_company, p_from, p_to) r
   where p_assets is null or r.asset_id = any (p_assets)
$$;

create or replace function public.report_due() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'name', s.name, 'kind', s.kind, 'company', c.name,
           'assets', case when s.asset_id is not null then to_jsonb(array[s.asset_id])
                          when s.group_id is not null then (select coalesce(jsonb_agg(a.id), '[]') from public.asset a where a.group_id = s.group_id and a.company_id = s.company_id) end,
           'filter', coalesce((select coalesce(a.person_name, a.alias) from public.asset a where a.id = s.asset_id and a.company_id = s.company_id),
                              (select g.name from public."group" g where g.id = s.group_id and g.company_id = s.company_id)),
           'manual', m.manual, 'period_to', case when m.manual then now() else x.slot end,
           'period_from', case when m.manual then now() else x.slot end - case s.frequency when 'daily' then interval '1 day' when 'weekly' then interval '7 days' else interval '1 month' end)), '[]')
    from public.report_schedule s
    join public.company c on c.id = s.company_id
    cross join lateral (select coalesce(c.timezone, 'America/Argentina/Buenos_Aires') tz) z
    cross join lateral (select ((now() at time zone z.tz)::date + make_time(s.hour, 0, 0)) at time zone z.tz slot) x
    cross join lateral (select s.run_requested_at is not null manual) m
   where m.manual or (s.active and now() >= x.slot and (s.last_run_at is null or s.last_run_at < x.slot)
     and (s.frequency = 'daily'
          or (s.frequency = 'weekly' and extract(isodow from now() at time zone z.tz) = s.weekday)
          or (s.frequency = 'monthly' and extract(day from now() at time zone z.tz) = s.monthday)))
$$;

revoke execute on function public.report_rows(uuid, text, timestamptz, timestamptz, uuid[]), public.report_km(uuid, timestamptz, timestamptz, uuid[]),
  public.report_due() from public, anon, authenticated;
grant execute on function public.report_rows(uuid, text, timestamptz, timestamptz, uuid[]), public.report_km(uuid, timestamptz, timestamptz, uuid[]),
  public.report_due() to service_role;
