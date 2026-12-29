-- 0030 — NC-01 Central de avisos (WhatsApp con respaldo por email) y AV-10 (toda alarma avisa).
-- Un solo punto de entrada: private.notify(). Encola una fila por contacto en `notification` y despierta a la
-- Edge Function notify-dispatch, que envía. Todo queda en el historial, también lo que no se pudo enviar.

-- ───────────── Utilidades ─────────────
-- ¿La hora local cae en la franja? Acepta franjas que cruzan la medianoche (22:00 a 06:00) y es inclusiva al minuto.
create or replace function private.in_window(p_time time, p_from time, p_to time) returns boolean
language sql immutable set search_path = '' as $$
  select case when p_from <= p_to then date_trunc('minute', p_time::interval) between p_from::interval and p_to::interval
              else date_trunc('minute', p_time::interval) >= p_from::interval or date_trunc('minute', p_time::interval) <= p_to::interval end
$$;

-- Llama a una Edge Function propia (la clave anon es pública; cada función solo procesa lo que está pendiente).
create or replace function private.call_function(p_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(
    url := 'https://ohmovnyeypeppswqxzhx.supabase.co/functions/v1/' || p_name,
    headers := jsonb_build_object('Content-Type', 'application/json',
      'Authorization', 'Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im9obW92bnlleXBlcHBzd3F4emh4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzQzNTQ1ODMsImV4cCI6MjA4OTkzMDU4M30.5jAlLgZkKNAv3-MhcyfVuGQQV6Q2lzfw2BaMTz_VRQU'),
    body := '{}'::jsonb, timeout_milliseconds := 30000);
end $$;

-- ───────────── Tablas ─────────────
create table public.contactos_aviso (
  id             uuid primary key default gen_random_uuid(),
  company_id     uuid not null references public.company on delete cascade,
  nombre         text not null check (length(trim(nombre)) between 2 and 80),
  telefono       text check (telefono ~ '^\+[1-9][0-9]{7,14}$'),            -- WhatsApp, formato internacional
  email          text check (email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
  severidad_min  int not null default 2 check (severidad_min between 1 and 3),
  tipos          text[] not null default '{}'                               -- vacío = todos
                 check (tipos <@ array['alarma','normalizacion','llegada','vencimiento','panico','reporte']::text[]),
  horario_desde  time not null default '00:00',
  horario_hasta  time not null default '23:59',
  activo         boolean not null default true,
  created_at     timestamptz not null default now(),
  check (telefono is not null or email is not null)
);
create index contactos_aviso_company_idx on public.contactos_aviso (company_id);

create table public.notification (
  id              bigint generated always as identity primary key,
  company_id      uuid not null references public.company on delete cascade,
  producto        text not null default 'avoir',
  tipo            text not null check (tipo in ('alarma','normalizacion','llegada','vencimiento','panico','reporte')),
  severidad       int not null check (severidad between 1 and 3),
  titulo          text not null,
  detalle         text not null default '',
  url             text,
  clave           text not null,                    -- antirrebote: qué cosa avisa (tipo de alarma + activo)
  contacto_id     uuid references public.contactos_aviso on delete set null,
  nombre          text,
  telefono        text,
  email           text,
  canal           text not null check (canal in ('whatsapp', 'email')),   -- canal en uso; pasa a email si WhatsApp falla
  plantilla       text not null,
  estado          text not null default 'pendiente' check (estado in ('pendiente','enviado','entregado','leido','fallido')),
  error_whatsapp  text,
  error           text,
  message_id      text,
  intentos        int not null default 0,
  next_attempt_at timestamptz not null default now(),
  ocurrido_at     timestamptz not null default now(),
  created_at      timestamptz not null default now(),
  sent_at         timestamptz
);
create index notification_company_idx on public.notification (company_id, id desc);
create index notification_clave_idx on public.notification (company_id, clave, created_at desc);
create index notification_due_idx on public.notification (next_attempt_at) where estado = 'pendiente';
create index notification_message_idx on public.notification (message_id) where message_id is not null;

-- ───────────── RLS: administran y ven los avisos admin y subadmin de la empresa ─────────────
alter table public.contactos_aviso enable row level security;
alter table public.notification enable row level security;
revoke all on public.contactos_aviso, public.notification from anon, authenticated;
grant select, insert, update, delete on public.contactos_aviso to authenticated;
grant select on public.notification to authenticated;
create policy contactos_aviso_all on public.contactos_aviso for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));
create policy notification_sel on public.notification for select to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));

-- ───────────── Entrada única ─────────────
-- p_contactos: [{nombre, telefono, email}] para avisar a alguien puntual (cliente final, destinatarios de un reporte);
-- null = los contactos de la empresa, según severidad, tipo y horario. Devuelve cuántos avisos encoló.
create or replace function private.notify(p_company uuid, p_tipo text, p_severidad int, p_titulo text, p_detalle text,
  p_clave text, p_url text default null, p_at timestamptz default now(), p_contactos jsonb default null,
  p_plantilla text default null) returns int
language plpgsql security definer set search_path = '' as $$
declare
  urgente boolean := p_severidad = 3 or p_tipo = 'panico';
  tz text; hora time; n int;
begin
  -- Dos avisos iguales a la vez: el segundo espera al primero y lo ve en el control de abajo.
  perform pg_advisory_xact_lock(hashtextextended(p_company::text || p_clave, 0));
  if not urgente and exists (select 1 from public.notification where company_id = p_company and clave = p_clave
                                and created_at > now() - interval '10 minutes') then
    return 0;
  end if;
  select coalesce(timezone, 'America/Argentina/Buenos_Aires') into tz from public.company where id = p_company;
  hora := (now() at time zone tz)::time;

  insert into public.notification (company_id, tipo, severidad, titulo, detalle, url, clave, contacto_id, nombre,
                                   telefono, email, canal, plantilla, ocurrido_at)
  select p_company, p_tipo, p_severidad, p_titulo, coalesce(p_detalle, ''), p_url, p_clave, d.id, d.nombre, d.telefono, d.email,
         case when d.telefono is not null then 'whatsapp' else 'email' end,
         coalesce(p_plantilla, case p_tipo when 'alarma' then 'alarma_iot' when 'normalizacion' then 'normalizacion_iot'
                                           when 'reporte' then 'reporte_listo' else p_tipo end),
         p_at
    from (
      select c.id, c.nombre, c.telefono, c.email from public.contactos_aviso c
       where p_contactos is null and c.company_id = p_company and c.activo
         and p_severidad >= c.severidad_min
         and (cardinality(c.tipos) = 0 or p_tipo = any (c.tipos))
         and (urgente or private.in_window(hora, c.horario_desde, c.horario_hasta))
      union all
      select null, x.nombre, nullif(x.telefono, ''), nullif(x.email, '')
        from jsonb_to_recordset(coalesce(p_contactos, '[]')) x(nombre text, telefono text, email text)
       where nullif(x.telefono, '') is not null or nullif(x.email, '') is not null
    ) d;
  get diagnostics n = row_count;
  if n > 0 then perform private.call_function('notify-dispatch'); end if;
  return n;
end $$;

-- ───────────── AV-10: toda alarma avisa ─────────────
create or replace function private.alarm_severity(p_type text) returns int
language sql immutable set search_path = '' as $$
  select case when p_type in ('panic', 'silent_panic', 'lone_worker_timeout', 'fall_detected') then 3
              when p_type = 'asset_not_seen' then 1 else 2 end
$$;

create or replace function private.notify_on_alarm() returns trigger
language plpgsql security definer set search_path = '' as $$
declare who text; label text; tz text; bat text; p_ts timestamptz; p_lat float8; p_lon float8;
begin
  select coalesce(a.person_name, a.alias) into who from public.asset a where a.id = new.asset_id;
  select coalesce(timezone, 'America/Argentina/Buenos_Aires') into tz from public.company where id = new.company_id;
  label := case new.type when 'panic' then 'Pánico' when 'silent_panic' then 'Pánico silencioso'
    when 'lone_worker_timeout' then 'Hombre solo sin respuesta' when 'fall_detected' then 'Posible caída'
    when 'overspeed' then 'Exceso de velocidad' when 'geozone' then 'Geozona' when 'patrol_incomplete' then 'Ronda incompleta'
    when 'patrol_not_started' then 'Ronda no iniciada' when 'asset_not_seen' then 'Activo no visto' else 'Alarma' end
    || coalesce(' · ' || who, '');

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
  -- Un error al avisar nunca puede impedir que la alarma quede registrada.
  raise warning 'notify_on_alarm: %', sqlerrm;
  return null;
end $$;
-- La alarma abierta que se repite (hits) vuelve a avisar: un pánico nuevo no puede quedar tapado por uno viejo sin cerrar.
create trigger alarm_notify after insert on public.alarm for each row execute function private.notify_on_alarm();
create trigger alarm_notify_upd after update on public.alarm for each row
  when (new.hits > old.hits or (new.status = 'closed' and old.status <> 'closed')) execute function private.notify_on_alarm();

-- ───────────── Envío (solo service_role) ─────────────
create or replace function public.notify_take(p_limit int default 50) returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    select id from public.notification where estado = 'pendiente' and next_attempt_at <= now()
     order by severidad desc, next_attempt_at limit p_limit for update skip locked
  ), upd as (
    update public.notification n set next_attempt_at = now() + interval '2 minutes', intentos = intentos + 1  -- reserva
      from due where n.id = due.id returning n.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'canal', u.canal, 'telefono', u.telefono, 'email', u.email,
           'plantilla', u.plantilla, 'titulo', u.titulo, 'detalle', u.detalle, 'url', u.url, 'empresa', c.name,
           'hora', to_char(u.ocurrido_at at time zone coalesce(c.timezone, 'America/Argentina/Buenos_Aires'), 'DD/MM HH24:MI'))), '[]')
    from upd u join public.company c on c.id = u.company_id
$$;

-- Resultado de un envío. Falla de WhatsApp → email si hay; falla temporal → hasta 3 intentos; si no, 'fallido'.
create or replace function public.notify_mark(p_id bigint, p_ok boolean, p_message_id text, p_error text, p_retry boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare n public.notification;
begin
  select * into n from public.notification where id = p_id for update;
  if n.id is null then return; end if;
  if p_ok then
    update public.notification set estado = 'enviado', message_id = p_message_id, error = null, sent_at = now() where id = p_id;
  elsif p_retry and n.intentos < 3 then
    update public.notification set error = left(p_error, 500), next_attempt_at = now() + make_interval(secs => 30 * n.intentos) where id = p_id;
  elsif n.canal = 'whatsapp' and n.email is not null then
    update public.notification set canal = 'email', estado = 'pendiente', error_whatsapp = left(p_error, 500), error = null,
      message_id = null, intentos = 0, next_attempt_at = now() where id = p_id;
  else
    update public.notification set estado = 'fallido', error = left(p_error, 500),
      error_whatsapp = case when canal = 'whatsapp' then left(p_error, 500) else error_whatsapp end where id = p_id;
  end if;
end $$;

-- Estado que informa Meta después de aceptar el mensaje (un número inexistente recién falla acá).
create or replace function public.notify_wa_status(p_message_id text, p_status text, p_error text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_id bigint;
begin
  select id into v_id from public.notification where message_id = p_message_id and canal = 'whatsapp';
  if v_id is null then return; end if;
  if p_status = 'failed' then
    perform public.notify_mark(v_id, false, null, coalesce(p_error, 'WhatsApp no pudo entregarlo'));
    perform private.call_function('notify-dispatch');
  elsif p_status = 'delivered' then
    update public.notification set estado = 'entregado' where id = v_id and estado = 'enviado';
  elsif p_status = 'read' then
    update public.notification set estado = 'leido' where id = v_id and estado in ('enviado', 'entregado');
  end if;
end $$;

-- "Enviar mensaje de prueba" desde la web.
create or replace function public.notify_test(p_contacto uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.contactos_aviso;
begin
  select * into c from public.contactos_aviso where id = p_contacto;
  if c.id is null or (public.is_super_admin() or (c.company_id = public.current_company_id()
      and public.current_user_role() in ('admin', 'subadmin'))) is not true then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if (select count(*) from public.notification where company_id = c.company_id and clave like 'prueba:%'
        and created_at > now() - interval '10 minutes') >= 10 then
    raise exception 'Ya mandaste 10 pruebas en 10 minutos. Esperá un rato.' using errcode = '54000';
  end if;
  perform private.notify(c.company_id, 'alarma', 3, 'Mensaje de prueba', 'Si lo recibiste, los avisos de Avoir te llegan bien.',
    'prueba:' || c.id, null, now(),
    jsonb_build_array(jsonb_build_object('nombre', c.nombre, 'telefono', c.telefono, 'email', c.email)));
end $$;

-- ───────────── Permisos ─────────────
revoke execute on function public.notify_take(int), public.notify_mark(bigint, boolean, text, text, boolean),
  public.notify_wa_status(text, text, text), public.notify_test(uuid) from public, anon, authenticated;
grant execute on function public.notify_take(int), public.notify_mark(bigint, boolean, text, text, boolean),
  public.notify_wa_status(text, text, text) to service_role;
grant execute on function public.notify_test(uuid) to authenticated;
revoke execute on function private.in_window(time, time, time), private.call_function(text), private.alarm_severity(text),
  private.notify(uuid, text, int, text, text, text, text, timestamptz, jsonb, text), private.notify_on_alarm() from public, anon, authenticated;

-- Reintentos: cada minuto, solo si hay algo vencido.
select cron.schedule('notify-dispatch', '* * * * *', $$
  select private.call_function('notify-dispatch')
   where exists (select 1 from public.notification where estado = 'pendiente' and next_attempt_at <= now())
$$);
