-- AV-01 — Hombre solo: check-in temporizado, detección de caída y pánico silencioso.
-- La app pregunta "¿Estás bien?" cada N minutos; el servidor vigila por su cuenta (si el teléfono se apaga
-- o queda sin señal, igual se dispara la alarma). Alarmas: lone_worker_timeout, fall_detected, silent_panic.

create table public.lone_worker_policy (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references public.company on delete cascade,
  name             text not null,
  asset_id         uuid references public.asset on delete cascade,   -- persona puntual
  group_id         uuid references public."group" on delete cascade, -- o grupo; ambos nulos = toda la empresa
  interval_min     int not null default 30 check (interval_min between 15 and 120),
  start_time       time not null default '00:00',
  end_time         time not null default '23:59',
  days             int[] not null default '{1,2,3,4,5,6,7}' check (days <@ '{1,2,3,4,5,6,7}'),  -- ISO: 1 = lunes
  fall_detection   boolean not null default true,
  fall_sensitivity text not null default 'media' check (fall_sensitivity in ('baja', 'media', 'alta')),
  active           boolean not null default true,
  created_at       timestamptz not null default now(),
  check (asset_id is null or group_id is null)
);
create index lone_worker_policy_company_idx on public.lone_worker_policy (company_id);

-- Último "estoy bien" por persona.
create table public.lone_worker_state (
  asset_id        uuid primary key references public.asset on delete cascade,
  company_id      uuid not null references public.company on delete cascade,
  last_checkin_at timestamptz not null
);

alter table public.lone_worker_policy enable row level security;
alter table public.lone_worker_state enable row level security;
create policy lone_worker_policy_sel on public.lone_worker_policy for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy lone_worker_policy_write on public.lone_worker_policy for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));
create policy lone_worker_state_sel on public.lone_worker_state for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select, insert, update, delete on public.lone_worker_policy to authenticated;
grant select on public.lone_worker_state to authenticated;

-- Política vigente ahora para una persona (persona > grupo > empresa), respetando días y horario local.
create or replace function private.lone_worker_policy_for(p_asset uuid, p_at timestamptz default now())
returns public.lone_worker_policy
language sql stable security definer set search_path = '' as $$
  select p.* from public.asset a
    join public.company c on c.id = a.company_id
    join public.lone_worker_policy p on p.company_id = a.company_id and p.active
         and (p.asset_id = a.id or p.group_id = a.group_id or (p.asset_id is null and p.group_id is null))
   where a.id = p_asset and a.active
     and extract(isodow from p_at at time zone coalesce(c.timezone, 'America/Argentina/Buenos_Aires'))::int = any (p.days)
     and (p_at at time zone coalesce(c.timezone, 'America/Argentina/Buenos_Aires'))::time between p.start_time and p.end_time
   order by (p.asset_id is not null) desc, (p.group_id is not null) desc, p.created_at
   limit 1
$$;

-- Inicio de la ventana de hoy (hora local) para una política.
create or replace function private.lone_worker_window_start(p_company uuid, p_start time, p_at timestamptz default now())
returns timestamptz language sql stable set search_path = '' as $$
  select (((p_at at time zone tz)::date + p_start) at time zone tz)
    from (select coalesce(timezone, 'America/Argentina/Buenos_Aires') tz from public.company where id = p_company) c
$$;

-- Próximo vencimiento: último check-in de hoy (o inicio del horario) + intervalo.
create or replace function private.lone_worker_due(p_asset uuid, p_pol public.lone_worker_policy, p_at timestamptz default now())
returns timestamptz language sql stable security definer set search_path = '' as $$
  select greatest(private.lone_worker_window_start(p_pol.company_id, p_pol.start_time, p_at),
                  coalesce((select last_checkin_at from public.lone_worker_state where asset_id = p_asset), '-infinity'))
         + make_interval(mins => p_pol.interval_min)
$$;

-- ── RPC de la app ──
create or replace function public.app_lone_worker() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); p public.lone_worker_policy;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  p := private.lone_worker_policy_for(a);
  if p.id is null then return jsonb_build_object('active', false); end if;
  return jsonb_build_object('active', true, 'policy', p.name, 'interval_min', p.interval_min,
    'fall_detection', p.fall_detection, 'fall_sensitivity', p.fall_sensitivity,
    'end_time', p.end_time, 'next_due_at', private.lone_worker_due(a, p));
end $$;

create or replace function public.app_lone_worker_checkin(p_lat double precision default null, p_lon double precision default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; d uuid; p public.lone_worker_policy;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select company_id into c from public.asset where id = a;
  select id into d from public.device where user_id = auth.uid() and kind = 'app' and active limit 1;
  insert into public.lone_worker_state (asset_id, company_id, last_checkin_at) values (a, c, now())
    on conflict (asset_id) do update set last_checkin_at = excluded.last_checkin_at;
  insert into public.event (company_id, device_id, asset_id, type, ts, geom, payload)
  values (c, d, a, 'lone_checkin', now(),
          case when p_lat is not null then public.st_setsrid(public.st_makepoint(p_lon, p_lat), 4326)::public.geography end, '{}');
  p := private.lone_worker_policy_for(a);
  return jsonb_build_object('next_due_at', case when p.id is not null then private.lone_worker_due(a, p) end);
end $$;

-- Caída detectada sin respuesta, pánico silencioso o vencimiento detectado por la propia app.
create or replace function public.app_lone_worker_alarm(p_kind text, p_lat double precision default null, p_lon double precision default null, p_detail text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; d uuid; g public.geography;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_kind not in ('fall_detected', 'silent_panic', 'lone_worker_timeout') then raise exception 'tipo inválido' using errcode = '22023'; end if;
  select company_id into c from public.asset where id = a;
  select id into d from public.device where user_id = auth.uid() and kind = 'app' and active limit 1;
  g := case when p_lat is not null then public.st_setsrid(public.st_makepoint(p_lon, p_lat), 4326)::public.geography end;
  insert into public.event (company_id, device_id, asset_id, type, ts, geom, payload)
  values (c, d, a, p_kind, now(), g, jsonb_build_object('detail', p_detail));
  perform private.raise_alarm(c, a, d, p_kind,
    case p_kind when 'fall_detected' then 'Posible caída sin respuesta'
                when 'silent_panic' then 'Pánico silencioso'
                else 'Hombre solo: no respondió el control' end
    || coalesce(' · ' || p_detail, ''), now());
end $$;

-- ── Vigía del servidor (pg_cron, cada minuto) ──
-- Vencido el control + 5 min de gracia (2 de aviso local + 3 de pre-alarma), alarma con la última posición.
create or replace function private.lone_worker_sweep() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; p public.lone_worker_policy; due timestamptz; n int := 0; pos text;
begin
  for r in select distinct a.id, a.company_id, coalesce(a.person_name, a.alias) who
             from public.asset a join public.lone_worker_policy lp on lp.company_id = a.company_id and lp.active
            where a.active loop
    p := private.lone_worker_policy_for(r.id);
    continue when p.id is null;
    due := private.lone_worker_due(r.id, p);
    continue when now() < due + interval '5 minutes';
    continue when exists (select 1 from public.alarm al where coalesce(al.asset_id, al.device_id) = r.id
                            and al.type = 'lone_worker_timeout' and al.status <> 'closed');
    select coalesce(' · última posición ' || to_char(l.ts at time zone 'America/Argentina/Buenos_Aires', 'HH24:MI')
                    || ' (' || round(l.lat::numeric, 5) || ', ' || round(l.lon::numeric, 5) || ')', '')
      into pos from public.asset_live l where l.asset_id = r.id;
    perform private.raise_alarm(r.company_id, r.id, null, 'lone_worker_timeout',
      'Hombre solo: ' || coalesce(r.who, 'sin nombre') || ' no respondió el control de las '
      || to_char(due at time zone 'America/Argentina/Buenos_Aires', 'HH24:MI') || coalesce(pos, ''), now());
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.app_lone_worker(), public.app_lone_worker_checkin(double precision, double precision),
  public.app_lone_worker_alarm(text, double precision, double precision, text) from public, anon;
grant execute on function public.app_lone_worker(), public.app_lone_worker_checkin(double precision, double precision),
  public.app_lone_worker_alarm(text, double precision, double precision, text) to authenticated;

select cron.schedule('lone-worker-sweep', '* * * * *', 'select private.lone_worker_sweep()');
