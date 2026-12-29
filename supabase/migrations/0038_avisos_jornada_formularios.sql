-- 0038 — AV-10: jornada no iniciada y formularios que avisan. Los dos se prenden a mano:
-- no todas las empresas usan fichaje, y no todo formulario merece un mensaje.
alter table public.work_schedule add column late_alert_min int check (late_alert_min between 5 and 240);  -- null = no avisa
alter table public.form_template add column notify boolean not null default false;

create or replace function private.alarm_label(p_type text) returns text
language sql immutable set search_path = '' as $$
  select case p_type when 'panic' then 'Pánico' when 'silent_panic' then 'Pánico silencioso'
    when 'lone_worker_timeout' then 'Hombre solo sin respuesta' when 'fall_detected' then 'Posible caída'
    when 'overspeed' then 'Exceso de velocidad' when 'geozone' then 'Geozona' when 'patrol_incomplete' then 'Ronda incompleta'
    when 'patrol_not_started' then 'Ronda no iniciada' when 'asset_not_seen' then 'Activo no visto'
    when 'shift_not_started' then 'Jornada no iniciada' else 'Alarma' end
$$;

create or replace function private.notify_on_alarm() returns trigger
language plpgsql security definer set search_path = '' as $$
declare who text; label text; tz text; bat text; p_ts timestamptz; p_lat float8; p_lon float8;
begin
  select coalesce(a.person_name, a.alias) into who from public.asset a where a.id = new.asset_id;
  select coalesce(timezone, 'America/Argentina/Buenos_Aires') into tz from public.company where id = new.company_id;
  label := private.alarm_label(new.type) || coalesce(' · ' || who, '');

  if tg_op = 'UPDATE' and new.status = 'closed' then
    perform private.notify(new.company_id, 'normalizacion', 1, 'Cerrada: ' || label, coalesce(new.description, ''),
      'cierre:' || new.id, 'https://avoir-seven.vercel.app/#/alarmas');
    return null;
  end if;

  -- Urgentes: última posición conocida, hora y batería, para poder actuar sin abrir la web.
  if private.alarm_severity(new.type) = 3 and new.asset_id is not null then
    select p.ts, public.st_y(p.geom::public.geometry), public.st_x(p.geom::public.geometry) into p_ts, p_lat, p_lon
      from public.position p where p.asset_id = new.asset_id order by p.ts desc limit 1;
    select d.status->>'battery' into bat from public.device d
     where d.asset_id = new.asset_id and d.status ? 'battery' order by d.status_at desc nulls last limit 1;
  end if;
  perform private.notify(new.company_id, case when new.type in ('panic', 'silent_panic') then 'panico' else 'alarma' end,
    private.alarm_severity(new.type), label,
    concat_ws(' · ', nullif(new.description, ''),
      case when p_ts is not null then format('Ubicación de las %s: https://maps.google.com/?q=%s,%s',
        to_char(p_ts at time zone tz, 'DD/MM HH24:MI'), round(p_lat::numeric, 5), round(p_lon::numeric, 5)) end,
      case when bat is not null then 'Batería ' || bat || '%' end),
    new.type || ':' || coalesce(new.asset_id::text, new.description, ''),
    'https://avoir-seven.vercel.app/#/alarmas', coalesce(new.last_event_ts, new.event_ts));
  return null;
exception when others then
  raise warning 'notify_on_alarm: %', sqlerrm;  -- un error al avisar nunca impide registrar la alarma
  return null;
end $$;

-- Cada 5 minutos: quien tenía que empezar hace más de N minutos y no fichó, salvo feriado, ausencia o licencia.
create or replace function private.shift_sweep(p_now timestamptz default now()) returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  -- Fichó más tarde: la alarma se cierra sola.
  update public.alarm al set status = 'closed', closed_at = p_now, resolution = 'Inició la jornada más tarde'
   where al.type = 'shift_not_started' and al.status <> 'closed'
     and exists (select 1 from public.event e where e.asset_id = al.asset_id and e.type = 'shift_start' and e.ts > al.last_event_ts);
  for r in
    select a.id, a.company_id, w.name, s.ini, s.fin, w.late_alert_min, c.timezone tz
      from public.work_schedule w
      join public.company c on c.id = w.company_id and c.active
      join public.asset_schedule sch on sch.schedule_id = w.id
      join public.asset a on a.id = sch.asset_id and a.active
      cross join lateral (select (p_now at time zone c.timezone)::date d) z
      cross join lateral jsonb_array_elements(coalesce(w.rules -> ((array['sun','mon','tue','wed','thu','fri','sat'])[extract(dow from z.d)::int + 1]), '[]')) x
      cross join lateral (select (z.d + (x->>0)::time) at time zone c.timezone ini, (z.d + (x->>1)::time) at time zone c.timezone fin) s
     where w.late_alert_min is not null and p_now >= s.ini + make_interval(mins => w.late_alert_min) and p_now < s.fin
       -- Con la jornada ya abierta (turno partido o entró antes) no hay nada que avisar.
       and coalesce((select e.type from public.event e where e.asset_id = a.id and e.type in ('shift_start', 'shift_end') and e.ts > s.ini - interval '12 hours'
                      order by e.ts desc limit 1), '') <> 'shift_start'
       and not exists (select 1 from public.event e where e.asset_id = a.id and e.type = 'shift_start' and e.ts >= s.ini)
       and not exists (select 1 from public.schedule_exception e where e.company_id = a.company_id and (e.asset_id is null or e.asset_id = a.id)
                        and e.kind <> 'extra' and e.starts_at <= p_now and e.ends_at > s.ini)
       and not exists (select 1 from public.alarm al where al.asset_id = a.id and al.type = 'shift_not_started' and al.last_event_ts = s.ini)
  loop
    perform private.raise_alarm(r.company_id, r.id, null, 'shift_not_started',
      format('Tenía que empezar a las %s (%s)', to_char(r.ini at time zone r.tz, 'HH24:MI'), r.name), r.ini);
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function private.notify_on_form() returns trigger
language plpgsql security definer set search_path = '' as $$
declare t text; who text;
begin
  select name into t from public.form_template where id = new.template_id and notify;
  if t is null then return null; end if;
  select coalesce(person_name, alias) into who from public.asset where id = new.asset_id;
  perform private.notify(new.company_id, 'alarma', 2, 'Formulario: ' || t, coalesce('Lo envió ' || who, 'Recibido') || '.',
    'form:' || new.id, 'https://avoir-seven.vercel.app/#/comprobante?id=' || new.id, new.ts);
  return null;
exception when others then raise warning 'notify_on_form: %', sqlerrm; return null;
end $$;
create trigger form_notify after insert on public.form_submission for each row execute function private.notify_on_form();

revoke execute on function private.alarm_label(text), private.shift_sweep(timestamptz), private.notify_on_form() from public, anon, authenticated;
select cron.schedule('shift-sweep', '*/5 * * * *', 'select private.shift_sweep()');
