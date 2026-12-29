-- AV-04 — Rondas con NFC o QR (vigilancia, limpieza, mantenimiento).
-- Una ronda es una lista ordenada de puntos de control con frecuencia y tolerancia. El vigilador marca cada punto
-- con el tag NFC o el QR impreso; el servidor valida tag + distancia (anti-fraude) y avisa si se saltea, no se
-- inicia o queda incompleta. QR impreso: "avoir:cp:<tag_uid>".

alter table public.control_point add column if not exists tag_uid text;
create unique index if not exists control_point_tag_uq on public.control_point (company_id, tag_uid) where tag_uid is not null;

create table public.patrol (
  id             uuid primary key default gen_random_uuid(),
  company_id     uuid not null references public.company on delete cascade,
  name           text not null,
  points         uuid[] not null check (cardinality(points) between 1 and 100),  -- control_point en orden
  frequency_min  int not null default 120 check (frequency_min between 15 and 1440),
  tolerance_min  int not null default 30 check (tolerance_min between 5 and 240),
  start_time     time not null default '00:00',
  end_time       time not null default '23:59',
  days           int[] not null default '{1,2,3,4,5,6,7}' check (days <@ '{1,2,3,4,5,6,7}'),
  asset_id       uuid references public.asset on delete set null,    -- asignada a una persona
  group_id       uuid references public."group" on delete set null,  -- o a un grupo; ambos nulos = cualquiera
  active         boolean not null default true,
  created_at     timestamptz not null default now()
);
create index patrol_company_idx on public.patrol (company_id);

create table public.patrol_run (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  patrol_id   uuid not null references public.patrol on delete cascade,
  asset_id    uuid references public.asset on delete set null,
  started_at  timestamptz not null default now(),
  finished_at timestamptz,
  status      text not null default 'in_progress' check (status in ('in_progress', 'completed', 'incomplete'))
);
create index patrol_run_patrol_idx on public.patrol_run (patrol_id, started_at desc);

create table public.patrol_check (
  id               bigint generated always as identity primary key,
  company_id       uuid not null references public.company on delete cascade,
  run_id           uuid not null references public.patrol_run on delete cascade,
  control_point_id uuid not null references public.control_point on delete cascade,
  ts               timestamptz not null default now(),
  geom             public.geography(Point, 4326),
  distance_m       int,
  method           text not null check (method in ('nfc', 'qr')),
  photo            text,
  note             text,
  unique (run_id, control_point_id)
);

alter table public.patrol enable row level security;
alter table public.patrol_run enable row level security;
alter table public.patrol_check enable row level security;
create policy patrol_sel on public.patrol for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy patrol_write on public.patrol for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin')));
create policy patrol_run_sel on public.patrol_run for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy patrol_check_sel on public.patrol_check for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select, insert, update, delete on public.patrol to authenticated;
grant select on public.patrol_run, public.patrol_check to authenticated;

-- ── RPC de la app ──
-- Rondas asignadas a mí (o a mi grupo o a cualquiera), con sus puntos en orden y la corrida abierta si la hay.
create or replace function public.app_patrols() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); ast public.asset;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into ast from public.asset where id = a;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', p.name, 'frequency_min', p.frequency_min, 'tolerance_min', p.tolerance_min,
      'points', (select jsonb_agg(jsonb_build_object('id', cp.id, 'name', cp.name, 'radius_m', cp.radius_m,
                   'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry),
                   'has_tag', cp.tag_uid is not null) order by o.n)
                   from unnest(p.points) with ordinality o(id, n) join public.control_point cp on cp.id = o.id),
      'open_run', (select jsonb_build_object('id', r.id, 'started_at', r.started_at,
                     'checked', (select coalesce(jsonb_agg(pc.control_point_id), '[]') from public.patrol_check pc where pc.run_id = r.id))
                     from public.patrol_run r where r.patrol_id = p.id and r.asset_id = a and r.status = 'in_progress'
                    order by r.started_at desc limit 1),
      'last_run_at', (select max(r.started_at) from public.patrol_run r where r.patrol_id = p.id)
    ) order by p.name)
    from public.patrol p
   where p.company_id = ast.company_id and p.active
     and (p.asset_id = a or p.group_id = ast.group_id or (p.asset_id is null and p.group_id is null))), '[]');
end $$;

create or replace function public.app_patrol_start(p_patrol uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; r uuid;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select company_id into c from public.patrol p where p.id = p_patrol and p.active
     and p.company_id = (select company_id from public.asset where id = a);
  if c is null then raise exception 'ronda inexistente' using errcode = '42501'; end if;
  select id into r from public.patrol_run where patrol_id = p_patrol and asset_id = a and status = 'in_progress';
  if r is null then
    insert into public.patrol_run (company_id, patrol_id, asset_id) values (c, p_patrol, a) returning id into r;
  end if;
  return r;
end $$;

-- Marca un punto. p_tag: uid del NFC o texto del QR ("avoir:cp:<uid>"). Valida tag y distancia (≤ máx(50 m, radio)).
create or replace function public.app_patrol_check(p_run uuid, p_point uuid, p_method text, p_tag text,
  p_lat double precision, p_lon double precision, p_note text default null, p_photo text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); r public.patrol_run; cp public.control_point; g public.geography; dist int; p public.patrol;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into r from public.patrol_run where id = p_run and asset_id = a and status = 'in_progress';
  if r.id is null then return jsonb_build_object('ok', false, 'reason', 'La ronda no está en curso'); end if;
  select * into p from public.patrol where id = r.patrol_id;
  if not (p_point = any (p.points)) then return jsonb_build_object('ok', false, 'reason', 'El punto no pertenece a esta ronda'); end if;
  if p_method not in ('nfc', 'qr') then raise exception 'método inválido' using errcode = '22023'; end if;
  select * into cp from public.control_point where id = p_point;
  if cp.tag_uid is null or regexp_replace(coalesce(p_tag, ''), '^avoir:cp:', '') <> cp.tag_uid then
    return jsonb_build_object('ok', false, 'reason', 'El tag no corresponde a este punto');
  end if;
  if p_lat is null or p_lon is null then return jsonb_build_object('ok', false, 'reason', 'Sin ubicación GPS'); end if;
  g := public.st_setsrid(public.st_makepoint(p_lon, p_lat), 4326)::public.geography;
  dist := round(public.st_distance(g, cp.geom));
  if dist > greatest(50, cp.radius_m) then
    return jsonb_build_object('ok', false, 'reason', format('Estás a %s m del punto', dist), 'distance_m', dist);
  end if;
  insert into public.patrol_check (company_id, run_id, control_point_id, geom, distance_m, method, note, photo)
  values (r.company_id, r.id, p_point, g, dist, p_method, p_note, p_photo)
  on conflict (run_id, control_point_id) do nothing;
  -- Completa sola cuando se marcaron todos los puntos.
  if (select count(*) from public.patrol_check where run_id = r.id) >= cardinality(p.points) then
    update public.patrol_run set status = 'completed', finished_at = now() where id = r.id;
  end if;
  return jsonb_build_object('ok', true, 'distance_m', dist,
    'remaining', cardinality(p.points) - (select count(*) from public.patrol_check where run_id = r.id));
end $$;

-- Terminar a mano: si faltan puntos queda incompleta y se avisa.
create or replace function public.app_patrol_finish(p_run uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); r public.patrol_run;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into r from public.patrol_run where id = p_run and asset_id = a and status = 'in_progress';
  if r.id is null then return jsonb_build_object('ok', false, 'reason', 'La ronda no está en curso'); end if;
  perform private.patrol_close(r.id);
  return jsonb_build_object('ok', true, 'status', (select status from public.patrol_run where id = r.id));
end $$;

-- Cierra una corrida: completa si están todos los puntos; si no, incompleta + alarma con los puntos salteados.
create or replace function private.patrol_close(p_run uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.patrol_run; p public.patrol; missing text;
begin
  select * into r from public.patrol_run where id = p_run;
  select * into p from public.patrol where id = r.patrol_id;
  select string_agg(cp.name, ', ' order by o.n) into missing
    from unnest(p.points) with ordinality o(id, n)
    join public.control_point cp on cp.id = o.id
    left join public.patrol_check pc on pc.run_id = r.id and pc.control_point_id = o.id
   where pc.id is null;
  if missing is null then
    update public.patrol_run set status = 'completed', finished_at = now() where id = r.id;
  else
    update public.patrol_run set status = 'incomplete', finished_at = now() where id = r.id;
    perform private.raise_alarm(r.company_id, r.asset_id, null, 'patrol_incomplete',
      format('Ronda "%s" incompleta: faltaron %s', p.name, missing), now());
  end if;
end $$;

-- ── Vigía (pg_cron, cada minuto) ──
-- 1) corridas abiertas que superaron frecuencia + tolerancia → se cierran (incompletas si faltan puntos)
-- 2) rondas que dentro de su horario no se iniciaron en frecuencia + tolerancia → alarma patrol_not_started
create or replace function private.patrol_sweep() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0; tz text; last timestamptz; win timestamptz;
begin
  for r in select pr.id from public.patrol_run pr join public.patrol p on p.id = pr.patrol_id
            where pr.status = 'in_progress'
              and pr.started_at < now() - make_interval(mins => p.frequency_min + p.tolerance_min) loop
    perform private.patrol_close(r.id);
    n := n + 1;
  end loop;

  for r in select p.*, coalesce(c.timezone, 'America/Argentina/Buenos_Aires') tzn from public.patrol p
             join public.company c on c.id = p.company_id where p.active loop
    tz := r.tzn;
    continue when not (extract(isodow from now() at time zone tz)::int = any (r.days)
                       and (now() at time zone tz)::time between r.start_time and r.end_time);
    win := (((now() at time zone tz)::date + r.start_time) at time zone tz);
    select max(started_at) into last from public.patrol_run where patrol_id = r.id;
    continue when greatest(coalesce(last, '-infinity'), win) + make_interval(mins => r.frequency_min + r.tolerance_min) > now();
    continue when exists (select 1 from public.alarm al where al.company_id = r.company_id and al.type = 'patrol_not_started'
                            and al.status <> 'closed' and al.description like '%"' || r.name || '"%');
    perform private.raise_alarm(r.company_id, r.asset_id, null, 'patrol_not_started',
      format('Ronda "%s" no iniciada (última: %s)', r.name,
             coalesce(to_char(last at time zone tz, 'DD/MM HH24:MI'), 'nunca')), now());
    n := n + 1;
  end loop;
  return n;
end $$;

-- Cumplimiento por ronda en un período: corridas, completas, puntos marcados sobre esperados.
create or replace function public.patrol_compliance(p_from timestamptz, p_to timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'patrol_id', p.id, 'name', p.name,
    'runs', (select count(*) from public.patrol_run r where r.patrol_id = p.id and r.started_at between p_from and p_to),
    'completed', (select count(*) from public.patrol_run r where r.patrol_id = p.id and r.status = 'completed' and r.started_at between p_from and p_to),
    'checks', (select count(*) from public.patrol_check pc join public.patrol_run r on r.id = pc.run_id
                where r.patrol_id = p.id and r.started_at between p_from and p_to),
    'expected_checks', cardinality(p.points) * (select count(*) from public.patrol_run r where r.patrol_id = p.id and r.started_at between p_from and p_to)
  ) order by p.name), '[]')
  from public.patrol p
  where p.company_id = public.current_company_id() or public.is_super_admin()
$$;

revoke execute on function public.app_patrols(), public.app_patrol_start(uuid),
  public.app_patrol_check(uuid, uuid, text, text, double precision, double precision, text, text),
  public.app_patrol_finish(uuid), public.patrol_compliance(timestamptz, timestamptz) from public, anon;
grant execute on function public.app_patrols(), public.app_patrol_start(uuid),
  public.app_patrol_check(uuid, uuid, text, text, double precision, double precision, text, text),
  public.app_patrol_finish(uuid), public.patrol_compliance(timestamptz, timestamptz) to authenticated;

select cron.schedule('patrol-sweep', '* * * * *', 'select private.patrol_sweep()');

-- Ajuste AV-01: si la última posición no es de las últimas 12 h, mostrar la fecha.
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
    select coalesce(' · última posición ' || to_char(l.ts at time zone 'America/Argentina/Buenos_Aires',
                      case when l.ts > now() - interval '12 hours' then 'HH24:MI' else 'DD/MM HH24:MI' end)
                    || ' (' || round(l.lat::numeric, 5) || ', ' || round(l.lon::numeric, 5) || ')', '')
      into pos from public.asset_live l where l.asset_id = r.id;
    perform private.raise_alarm(r.company_id, r.id, null, 'lone_worker_timeout',
      'Hombre solo: ' || coalesce(r.who, 'sin nombre') || ' no respondió el control de las '
      || to_char(due at time zone 'America/Argentina/Buenos_Aires', 'HH24:MI') || coalesce(pos, ''), now());
    n := n + 1;
  end loop;
  return n;
end $$;
