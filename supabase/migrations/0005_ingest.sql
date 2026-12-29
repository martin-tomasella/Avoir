-- 0005 — Ingesta canónica (app y colector), pánico → alarma, Realtime.
-- Contrato: lote JSON de mensajes {kind:"position"|"event"|"status", ts, ...}.
-- ponytail: position sin particionar; particionar (pg_partman) cuando el volumen lo pida.

-- ── Columnas e índices ──────────────────────────────────────────────────────
alter table public.device
  add column if not exists user_id uuid references public.app_user(id) on delete set null,
  add column if not exists status jsonb not null default '{}',
  add column if not exists status_at timestamptz;
alter table public.device drop constraint if exists device_user_chk;
alter table public.device add constraint device_user_chk check (kind = 'app' or user_id is null);
create unique index if not exists device_hw_identifier_uq on public.device(identifier) where kind = 'hardware';
create unique index if not exists device_app_user_active_uq on public.device(user_id) where kind = 'app' and active;

create unique index if not exists position_dedup_uq on public.position(device_id, ts);
create index if not exists position_asset_ts_idx on public.position(asset_id, ts desc);
create unique index if not exists event_dedup_uq on public.event(device_id, type, ts);
create index if not exists event_device_idx on public.event(device_id);

alter table public.alarm
  add column if not exists device_id uuid references public.device(id) on delete set null,
  add column if not exists event_id bigint,
  add column if not exists last_event_ts timestamptz,
  add column if not exists hits int not null default 1;
-- Una sola alarma abierta por activo (o device) y tipo.
create unique index if not exists alarm_open_uq on public.alarm ((coalesce(asset_id, device_id)), type)
  where status <> 'closed';
create index if not exists alarm_asset_idx on public.alarm(asset_id);
create index if not exists alarm_device_idx on public.alarm(device_id);

-- ── Helpers de parseo tolerante (un elemento malo no tira el lote) ───────────
create or replace function private.try_ts(p text) returns timestamptz
  language plpgsql stable set search_path = '' as $$
begin
  return p::timestamptz;
exception when others then
  return null;
end $$;

create or replace function private.num(p jsonb) returns float8
  language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p) = 'number' then (p #>> '{}')::float8 end
$$;

create or replace function private.obj(p jsonb) returns jsonb
  language sql immutable set search_path = '' as $$
  select case when jsonb_typeof(p) = 'object' and octet_length(p::text) <= 4096 then p else '{}'::jsonb end
$$;

-- ── Núcleo: ingest(device, lote) ─────────────────────────────────────────────
create or replace function private.ingest(p_device uuid, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare
  d public.device;
  v_all int; v_valid int; v_pos int; v_evt int;
  v_st jsonb; v_st_ts timestamptz;
begin
  if p_msgs is null or jsonb_typeof(p_msgs) <> 'array' then
    raise exception 'bad_batch' using errcode = '22023';
  end if;
  v_all := jsonb_array_length(p_msgs);
  if v_all > 500 then
    raise exception 'batch_too_large' using errcode = '22023';
  end if;

  select * into d from public.device where id = p_device and active;
  if not found then
    return jsonb_build_object('unknown', true);
  end if;

  with m as (
    select e, e->>'kind' as kind, private.try_ts(e->>'ts') as ts,
           private.num(e->'lat') as lat, private.num(e->'lon') as lon
    from jsonb_array_elements(p_msgs) e
  ), v as (
    select * from m
    where ts between now() - interval '7 days' and now() + interval '5 minutes'
      and (lat is null or lat between -90 and 90)
      and (lon is null or lon between -180 and 180)
      and (   (kind = 'position' and lat is not null and lon is not null)
           or (kind = 'event' and e->>'type' in ('panic','shift_start','shift_end','sensor_temp','sensor_hum','power_cut','input'))
           or (kind = 'status'))
  ), p as (
    insert into public.position(company_id, device_id, asset_id, ts, geom, speed, heading, altitude, satellites, attributes)
    select d.company_id, d.id, d.asset_id, v.ts,
           public.st_setsrid(public.st_makepoint(v.lon, v.lat), 4326)::public.geography,
           private.num(v.e->'speed'), private.num(v.e->'heading'), private.num(v.e->'altitude'),
           case when private.num(v.e->'satellites') between 0 and 255 then private.num(v.e->'satellites')::smallint end,
           private.obj(v.e->'attributes')
    from v where v.kind = 'position'
    on conflict (device_id, ts) do nothing
    returning 1
  ), ev as (
    insert into public.event(company_id, device_id, asset_id, type, ts, geom, payload)
    select d.company_id, d.id, d.asset_id, v.e->>'type', v.ts,
           case when v.lat is not null and v.lon is not null
                then public.st_setsrid(public.st_makepoint(v.lon, v.lat), 4326)::public.geography end,
           private.obj(v.e->'payload')
    from v where v.kind = 'event'
    on conflict (device_id, type, ts) do nothing
    returning 1
  ), s as (
    select (v.e - 'kind' - 'ts') as st, v.ts from v where v.kind = 'status' order by v.ts desc limit 1
  )
  select (select count(*) from v), (select count(*) from p), (select count(*) from ev),
         (select st from s), (select ts from s)
    into v_valid, v_pos, v_evt, v_st, v_st_ts;

  update public.device set
    last_report_at = now(),
    status    = case when v_st is not null and (status_at is null or v_st_ts > status_at) then status || v_st else status end,
    status_at = case when v_st is not null and (status_at is null or v_st_ts > status_at) then v_st_ts else status_at end
  where id = d.id;

  return jsonb_build_object('received', v_all, 'pos', v_pos, 'evt', v_evt, 'rejected', v_all - v_valid);
end $$;
revoke execute on function private.ingest(uuid, jsonb) from public, anon, authenticated;

-- ── Pánico → alarma (misma transacción que el evento) ────────────────────────
create or replace function private.on_panic() returns trigger
  language plpgsql security definer set search_path = '' as $$
begin
  if new.ts < now() - interval '10 minutes' then
    return null;  -- buffer reenviado: no abre alarma
  end if;
  insert into public.alarm(company_id, asset_id, device_id, event_id, type, status, description, event_ts, last_event_ts)
  values (new.company_id, new.asset_id, new.device_id, new.id, 'panic', 'active', 'Botón de pánico', new.ts, new.ts)
  on conflict ((coalesce(asset_id, device_id)), type) where status <> 'closed'
  do update set hits = public.alarm.hits + 1,
                last_event_ts = greatest(public.alarm.last_event_ts, excluded.last_event_ts);
  return null;
end $$;
drop trigger if exists event_panic on public.event;
create trigger event_panic after insert on public.event
  for each row when (new.type = 'panic') execute function private.on_panic();

-- ── Entrada del colector para trackers (el rol `collector` se crea con el gateway) ─
create schema if not exists collector_api;
revoke all on schema collector_api from public, anon, authenticated;
create or replace function collector_api.ingest_device(p_identifier text, p_msgs jsonb) returns jsonb
  language sql security definer set search_path = '' as $$
  select coalesce(
    private.ingest((select d.id from public.device d join public.company c on c.id = d.company_id and c.active
                    where d.identifier = p_identifier and d.kind = 'hardware' and d.active), p_msgs),
    jsonb_build_object('unknown', true))
$$;
revoke execute on function collector_api.ingest_device(text, jsonb) from public, anon, authenticated;

-- ── Entrada de la app (llega vía colector con el JWT del usuario) ────────────
create or replace function public.register_app_device(p_install text) returns uuid
  language plpgsql security definer set search_path = '' as $$
declare
  u public.app_user; ex public.device; v uuid;
begin
  if p_install is null or length(p_install) not between 8 and 64 then
    raise exception 'bad_install' using errcode = '22023';
  end if;
  select * into u from public.app_user where id = auth.uid() and active;
  if not found or u.company_id is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select * into ex from public.device where company_id = u.company_id and identifier = p_install;
  if found and (ex.kind <> 'app' or ex.user_id is distinct from u.id) then
    raise exception 'forbidden' using errcode = '42501';  -- no secuestrar devices ajenos
  end if;
  update public.device set active = false
   where user_id = u.id and kind = 'app' and active and id is distinct from ex.id;
  if ex.id is not null then
    update public.device set active = true where id = ex.id;
    v := ex.id;
  else
    insert into public.device(company_id, kind, identifier, protocol, user_id, active)
    values (u.company_id, 'app', p_install, 'app', u.id, true)
    returning id into v;
  end if;
  return v;
end $$;
revoke execute on function public.register_app_device(text) from public, anon;
grant execute on function public.register_app_device(text) to authenticated;

create or replace function public.ingest_app(p_install text, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  select d.id into v
    from public.device d
    join public.app_user u on u.id = d.user_id and u.active
    join public.company c on c.id = d.company_id and c.active
   where d.user_id = auth.uid() and d.kind = 'app' and d.identifier = p_install and d.active;
  if v is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return private.ingest(v, p_msgs);
end $$;
revoke execute on function public.ingest_app(text, jsonb) from public, anon;
grant execute on function public.ingest_app(text, jsonb) to authenticated;

-- ── Realtime: alarmas y estado de devices (position NO se publica) ───────────
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'alarm') then
    alter publication supabase_realtime add table public.alarm;
  end if;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'device') then
    alter publication supabase_realtime add table public.device;
  end if;
end $$;
