-- AV-07 reportes programados · AV-05 tags BLE para activos.

-- ───────────── AV-07: reportes programados ─────────────
create table public.report_schedule (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  name        text not null,
  kind        text not null check (kind in ('visits', 'tasks', 'alarms', 'forms', 'patrols', 'workday')),
  frequency   text not null check (frequency in ('daily', 'weekly', 'monthly')),
  hour        int not null default 8 check (hour between 0 and 23),
  weekday     int not null default 1 check (weekday between 1 and 7),     -- semanal: ISO, 1 = lunes
  monthday    int not null default 1 check (monthday between 1 and 28),   -- mensual
  recipients  text[] not null check (cardinality(recipients) between 1 and 20),
  active      boolean not null default true,
  last_run_at timestamptz,
  created_at  timestamptz not null default now()
);
create table public.report_run (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  schedule_id uuid references public.report_schedule on delete set null,
  kind        text not null,
  period_from timestamptz not null,
  period_to   timestamptz not null,
  rows        int,
  file_path   text,
  status      text not null default 'pending' check (status in ('pending', 'generated', 'sent', 'error')),
  error       text,
  created_at  timestamptz not null default now()
);
create index report_run_company_idx on public.report_run (company_id, created_at desc);

alter table public.report_schedule enable row level security;
alter table public.report_run enable row level security;
create policy report_schedule_sel on public.report_schedule for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy report_schedule_write on public.report_schedule for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));
create policy report_run_sel on public.report_run for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select, insert, update, delete on public.report_schedule to authenticated;
grant select on public.report_run to authenticated;

-- Filas planas de cada reporte (las usa la Edge Function report-run con service_role).
create or replace function public.report_rows(p_company uuid, p_kind text, p_from timestamptz, p_to timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare tz text := (select coalesce(timezone, 'America/Argentina/Buenos_Aires') from public.company where id = p_company);
  f text := 'DD/MM/YYYY HH24:MI';
begin
  return coalesce(case p_kind
  when 'visits' then (select jsonb_agg(jsonb_build_object('Fecha', to_char(v.scheduled_at at time zone tz, f), 'Cliente', c.name,
      'Agente', coalesce(a.person_name, a.alias), 'Estado', v.status, 'Llegada', to_char(v.checkin_at at time zone tz, f),
      'Salida', to_char(v.checkout_at at time zone tz, f), 'Notas', v.notes) order by v.scheduled_at)
      from public.visit v left join public.client c on c.id = v.client_id left join public.asset a on a.id = v.asset_id
     where v.company_id = p_company and v.scheduled_at >= p_from and v.scheduled_at < p_to)
  when 'tasks' then (select jsonb_agg(jsonb_build_object('Número', t.number, 'Título', t.title, 'Estado', t.status,
      'Prioridad', t.priority, 'Agente', coalesce(a.person_name, a.alias), 'Creada', to_char(t.created_at at time zone tz, f),
      'Terminada', to_char(t.finished_at at time zone tz, f)) order by t.created_at)
      from public.task t left join public.asset a on a.id = t.asset_id
     where t.company_id = p_company and t.created_at >= p_from and t.created_at < p_to)
  when 'alarms' then (select jsonb_agg(jsonb_build_object('Tipo', al.type, 'Detalle', al.description,
      'Agente', coalesce(a.person_name, a.alias), 'Fecha', to_char(al.event_ts at time zone tz, f), 'Estado', al.status,
      'Cerrada', to_char(al.closed_at at time zone tz, f), 'Repeticiones', al.hits) order by al.event_ts)
      from public.alarm al left join public.asset a on a.id = al.asset_id
     where al.company_id = p_company and al.event_ts >= p_from and al.event_ts < p_to)
  when 'forms' then (select jsonb_agg(jsonb_build_object('Formulario', ft.name, 'Agente', coalesce(a.person_name, a.alias),
      'Cliente', c.name, 'Fecha', to_char(fs.ts at time zone tz, f), 'Datos', fs.data::text,
      'Íntegro', case when fs.hash = private.form_hash(fs) then 'Sí' else 'NO' end) order by fs.ts)
      from public.form_submission fs left join public.form_template ft on ft.id = fs.template_id
      left join public.asset a on a.id = fs.asset_id left join public.client c on c.id = fs.client_id
     where fs.company_id = p_company and fs.ts >= p_from and fs.ts < p_to)
  when 'patrols' then (select jsonb_agg(jsonb_build_object('Ronda', p.name, 'Agente', coalesce(a.person_name, a.alias),
      'Inicio', to_char(r.started_at at time zone tz, f), 'Fin', to_char(r.finished_at at time zone tz, f), 'Estado', r.status,
      'Puntos marcados', (select count(*) from public.patrol_check pc where pc.run_id = r.id), 'Puntos totales', cardinality(p.points))
      order by r.started_at)
      from public.patrol_run r join public.patrol p on p.id = r.patrol_id left join public.asset a on a.id = r.asset_id
     where r.company_id = p_company and r.started_at >= p_from and r.started_at < p_to)
  when 'workday' then (select jsonb_agg(jsonb_build_object('Agente', x.who, 'Día', to_char(x.d, 'DD/MM/YYYY'),
      'Inicio', to_char(x.ini at time zone tz, 'HH24:MI'), 'Fin', to_char(x.fin at time zone tz, 'HH24:MI'),
      'Horas', round(extract(epoch from (x.fin - x.ini)) / 3600, 2)) order by x.d, x.who)
      from (select coalesce(a.person_name, a.alias) who, (e.ts at time zone tz)::date d,
                   min(e.ts) filter (where e.type = 'shift_start') ini, max(e.ts) filter (where e.type = 'shift_end') fin
              from public.event e join public.asset a on a.id = e.asset_id
             where e.company_id = p_company and e.type in ('shift_start', 'shift_end') and e.ts >= p_from and e.ts < p_to
             group by 1, 2) x)
  end, '[]');
end $$;

-- Programaciones vencidas: el período cubre desde la corrida anterior hasta el horario programado de hoy.
create or replace function public.report_due() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'name', s.name, 'kind', s.kind,
           'recipients', s.recipients, 'company', c.name, 'period_to', x.slot,
           'period_from', case s.frequency when 'daily' then x.slot - interval '1 day'
                                            when 'weekly' then x.slot - interval '7 days'
                                            else x.slot - interval '1 month' end)), '[]')
    from public.report_schedule s
    join public.company c on c.id = s.company_id
    cross join lateral (select coalesce(c.timezone, 'America/Argentina/Buenos_Aires') tz) z
    cross join lateral (select ((now() at time zone z.tz)::date + make_time(s.hour, 0, 0)) at time zone z.tz slot) x
   where s.active and now() >= x.slot and (s.last_run_at is null or s.last_run_at < x.slot)
     and (s.frequency = 'daily'
          or (s.frequency = 'weekly' and extract(isodow from now() at time zone z.tz) = s.weekday)
          or (s.frequency = 'monthly' and extract(day from now() at time zone z.tz) = s.monthday))
$$;

-- Corrida manual desde la web: "Enviar ahora" (marca la programación como vencida).
create or replace function public.report_run_now(p_schedule uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.report_schedule set last_run_at = null, hour = least(hour, extract(hour from now() at time zone 'America/Argentina/Buenos_Aires')::int)
   where id = p_schedule and (public.is_super_admin() or (company_id = public.current_company_id()
         and public.current_user_role() in ('admin', 'subadmin')));
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;
end $$;

insert into storage.buckets (id, name, public) values ('reports', 'reports', false) on conflict (id) do nothing;

revoke execute on function public.report_rows(uuid, text, timestamptz, timestamptz), public.report_due() from public, anon, authenticated;
grant execute on function public.report_rows(uuid, text, timestamptz, timestamptz), public.report_due() to service_role;
revoke execute on function public.report_run_now(uuid) from public, anon;
grant execute on function public.report_run_now(uuid) to authenticated;

-- Cada 15 minutos (los horarios son por hora completa).
select cron.schedule('report-dispatch', '*/15 * * * *', $$
  select net.http_post(
    url := 'https://ohmovnyeypeppswqxzhx.supabase.co/functions/v1/report-run',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9obW92bnlleXBlcHBzd3F4emh4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQzNTQ1ODMsImV4cCI6MjA4OTkzMDU4M30.5jAlLgZkKNAv3-MhcyfVuGQQV6Q2lzfw2BaMTz_VRQU'),
    body := '{}'::jsonb, timeout_milliseconds := 60000)
$$);

-- ───────────── AV-05: tags BLE ─────────────
create table public.ble_tag (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references public.company on delete cascade,
  uid              text not null,                       -- MAC o UUID/major/minor del beacon
  name             text not null,                       -- "Taladro Bosch #3"
  critical         boolean not null default false,
  alert_after_days int not null default 3 check (alert_after_days between 1 and 90),
  last_seen_at     timestamptz,
  last_geom        public.geography(Point, 4326),
  last_seen_by     uuid references public.asset on delete set null,
  created_at       timestamptz not null default now(),
  unique (company_id, uid)
);
create table public.ble_sighting (
  id         bigint generated always as identity primary key,
  company_id uuid not null references public.company on delete cascade,
  tag_id     uuid not null references public.ble_tag on delete cascade,
  seen_by    uuid references public.asset on delete set null,
  ts         timestamptz not null,
  geom       public.geography(Point, 4326),
  rssi       int
);
create index ble_sighting_tag_idx on public.ble_sighting (tag_id, ts desc);

alter table public.ble_tag enable row level security;
alter table public.ble_sighting enable row level security;
create policy ble_tag_sel on public.ble_tag for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy ble_tag_write on public.ble_tag for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));
create policy ble_sighting_sel on public.ble_sighting for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select, insert, update, delete on public.ble_tag to authenticated;
grant select on public.ble_sighting to authenticated;

-- UIDs que la app tiene que buscar (solo los de su empresa).
create or replace function public.app_ble_tags() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(t.uid), '[]') from public.ble_tag t
   where t.company_id = (select company_id from public.asset where id = private.my_app_asset())
$$;

-- La app reporta lo que vio: [{uid, rssi, ts, lat, lon}] (máx. 200). Guarda un avistaje cada 5 min por tag.
create or replace function public.app_ble_report(p_rows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; r jsonb; t public.ble_tag; ts timestamptz; g public.geography; n int := 0;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 200 then raise exception 'máximo 200' using errcode = '22023'; end if;
  select company_id into c from public.asset where id = a;
  for r in select * from jsonb_array_elements(p_rows) loop
    select * into t from public.ble_tag where company_id = c and uid = r->>'uid';
    continue when t.id is null;
    ts := least(coalesce(private.try_ts(r->>'ts'), now()), now());
    g := case when r ? 'lat' then public.st_setsrid(public.st_makepoint((r->>'lon')::float8, (r->>'lat')::float8), 4326)::public.geography end;
    continue when t.last_seen_at is not null and ts < t.last_seen_at + interval '5 minutes';
    insert into public.ble_sighting (company_id, tag_id, seen_by, ts, geom, rssi) values (c, t.id, a, ts, g, (r->>'rssi')::int);
    update public.ble_tag set last_seen_at = ts, last_geom = coalesce(g, last_geom), last_seen_by = a where id = t.id;
    -- Si estaba en alarma por no verse, se cierra sola.
    update public.alarm set status = 'closed', closed_at = now()
     where company_id = c and type = 'asset_not_seen' and status <> 'closed' and description like '%' || t.name || '%';
    n := n + 1;
  end loop;
  return n;
end $$;

-- Diario: activos críticos que nadie vio en N días.
create or replace function private.ble_sweep() returns int
language plpgsql security definer set search_path = '' as $$
declare t record; n int := 0;
begin
  for t in select * from public.ble_tag where critical
             and coalesce(last_seen_at, created_at) < now() - make_interval(days => alert_after_days) loop
    continue when exists (select 1 from public.alarm where company_id = t.company_id and type = 'asset_not_seen'
                            and status <> 'closed' and description like '%' || t.name || '%');
    perform private.raise_alarm(t.company_id, null, null, 'asset_not_seen',
      format('"%s" no se ve hace más de %s días (último: %s)', t.name, t.alert_after_days,
             coalesce(to_char(t.last_seen_at at time zone 'America/Argentina/Buenos_Aires', 'DD/MM HH24:MI'), 'nunca')), now());
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.app_ble_tags(), public.app_ble_report(jsonb) from public, anon;
grant execute on function public.app_ble_tags(), public.app_ble_report(jsonb) to authenticated;
select cron.schedule('ble-sweep', '0 11 * * *', 'select private.ble_sweep()');
