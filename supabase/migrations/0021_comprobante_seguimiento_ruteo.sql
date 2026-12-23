-- AV-11 comprobante verificable · NC-03 link público de seguimiento · AV-02 ruteo de visitas.

-- ───────────── AV-11: huella de cada formulario ─────────────
-- sha256 del contenido al momento de recibirlo; si alguien edita la fila, form_receipt() lo detecta.
alter table public.form_submission add column if not exists hash text;

create or replace function private.form_hash(f public.form_submission) returns text
language sql immutable set search_path = '' as $$
  select encode(extensions.digest(jsonb_build_object(
    'company', f.company_id, 'template', f.template_id, 'asset', f.asset_id, 'user', f.user_id,
    'client', f.client_id, 'task', f.task_id, 'ts', f.ts, 'data', f.data, 'files', f.files,
    'geom', public.st_astext(f.geom::public.geometry))::text, 'sha256'), 'hex')
$$;

create or replace function private.form_set_hash() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.hash := private.form_hash(new);
  return new;
end $$;
create trigger form_hash before insert on public.form_submission
  for each row execute function private.form_set_hash();

update public.form_submission f set hash = private.form_hash(f) where hash is null;

-- Datos del comprobante + si la huella coincide (la usa el PDF de la web y el link público).
create or replace function public.form_receipt(p_id uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', f.id, 'template', t.name, 'ts', f.ts, 'data', f.data, 'files', f.files,
    'lat', public.st_y(f.geom::public.geometry), 'lon', public.st_x(f.geom::public.geometry),
    'asset', coalesce(a.person_name, a.alias), 'client', c.name,
    'hash', f.hash, 'intact', f.hash = private.form_hash(f))
  from public.form_submission f
  left join public.form_template t on t.id = f.template_id
  left join public.asset a on a.id = f.asset_id
  left join public.client c on c.id = f.client_id
  where f.id = p_id and (f.company_id = public.current_company_id() or public.is_super_admin())
$$;

-- ───────────── AV-02: plan de ruta del día ─────────────
create table public.route_plan (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references public.company on delete cascade,
  asset_id     uuid not null references public.asset on delete cascade,
  day          date not null,
  km           numeric(8,2),
  minutes      int,
  polyline     text,                 -- geojson LineString
  published_at timestamptz,
  created_at   timestamptz not null default now(),
  unique (asset_id, day)
);
alter table public.visit add column if not exists route_order int;
alter table public.visit add column if not exists eta timestamptz;
alter table public.visit add column if not exists route_plan_id uuid references public.route_plan on delete set null;

alter table public.route_plan enable row level security;
create policy route_plan_sel on public.route_plan for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select on public.route_plan to authenticated;

-- Visitas del día de una persona con coordenadas (de su punto de control) para el optimizador.
create or replace function public.route_candidates(p_asset uuid, p_day date) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('visit_id', v.id, 'client', c.name, 'scheduled_at', v.scheduled_at,
           'status', v.status, 'route_order', v.route_order, 'eta', v.eta,
           'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry))
           order by coalesce(v.route_order, 999), v.scheduled_at), '[]')
    from public.visit v
    join public.company co on co.id = v.company_id
    left join public.client c on c.id = v.client_id
    left join public.control_point cp on cp.id = c.control_point_id
   where v.asset_id = p_asset and v.status in ('scheduled', 'in_progress')
     and (v.scheduled_at at time zone coalesce(co.timezone, 'America/Argentina/Buenos_Aires'))::date = p_day
     and (v.company_id = public.current_company_id() or public.is_super_admin())
$$;

-- Guarda el orden (y lo publica a la app si p_publish).
create or replace function public.route_plan_save(p_asset uuid, p_day date, p_visits uuid[], p_etas timestamptz[],
  p_km numeric, p_minutes int, p_polyline text, p_publish boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c uuid; rp uuid;
begin
  select company_id into c from public.asset where id = p_asset;
  if not (public.is_super_admin() or (c = public.current_company_id()
          and public.current_user_role() in ('admin', 'subadmin', 'operator'))) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.route_plan (company_id, asset_id, day, km, minutes, polyline, published_at)
  values (c, p_asset, p_day, p_km, p_minutes, p_polyline, case when p_publish then now() end)
  on conflict (asset_id, day) do update set km = excluded.km, minutes = excluded.minutes, polyline = excluded.polyline,
    published_at = coalesce(excluded.published_at, public.route_plan.published_at)
  returning id into rp;
  update public.visit v set route_order = o.n, eta = p_etas[o.n], route_plan_id = rp
    from unnest(p_visits) with ordinality o(id, n)
   where v.id = o.id and v.company_id = c and v.asset_id = p_asset;
  return rp;
end $$;

-- La app ve las visitas en el orden de la ruta publicada, con ETA.
create or replace function public.app_my_visits() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', v.id, 'scheduled_at', v.scheduled_at, 'status', v.status, 'notes', v.notes,
             'route_order', case when rp.published_at is not null then v.route_order end,
             'eta', case when rp.published_at is not null then v.eta end,
             'client', jsonb_build_object('id', c.id, 'name', c.name, 'address', c.address, 'phone', c.phone),
             'place', case when cp.id is not null then jsonb_build_object('name', cp.name, 'radius_m', cp.radius_m,
                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end)
             order by (case when rp.published_at is not null then v.route_order end) nulls last, v.scheduled_at)
      from public.visit v
      left join public.route_plan rp on rp.id = v.route_plan_id
      left join public.client c on c.id = v.client_id
      left join public.control_point cp on cp.id = c.control_point_id
     where v.asset_id = a and v.status in ('scheduled','in_progress')
       and v.scheduled_at < now() + interval '7 days'), '[]'::jsonb);
end $$;

-- ───────────── NC-03: link público de seguimiento de una visita ─────────────
create table public.share_link (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  visit_id    uuid not null references public.visit on delete cascade,
  token       text not null unique default encode(extensions.gen_random_bytes(18), 'hex'),
  expires_at  timestamptz not null default now() + interval '24 hours',
  revoked_at  timestamptz,
  created_at  timestamptz not null default now()
);
alter table public.share_link enable row level security;
create policy share_link_sel on public.share_link for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
grant select on public.share_link to authenticated;

create or replace function public.visit_share_create(p_visit uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.visit; t text;
begin
  select * into v from public.visit where id = p_visit;
  if v.id is null or not (public.is_super_admin() or (v.company_id = public.current_company_id()
      and public.current_user_role() in ('admin', 'subadmin', 'operator'))) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select token into t from public.share_link where visit_id = v.id and revoked_at is null and expires_at > now();
  if t is null then
    insert into public.share_link (company_id, visit_id, expires_at)
    values (v.company_id, v.id, greatest(now(), v.scheduled_at) + interval '24 hours') returning token into t;
  end if;
  return t;
end $$;

-- Al terminar la visita, el link vence 2 h después.
create or replace function private.share_link_on_visit_done() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('done', 'missed', 'cancelled') and old.status is distinct from new.status then
    update public.share_link set expires_at = least(expires_at, now() + interval '2 hours')
     where visit_id = new.id and revoked_at is null;
  end if;
  return null;
end $$;
create trigger visit_share_expire after update of status on public.visit
  for each row execute function private.share_link_on_visit_done();

-- Lo que ve el cliente final sin login: nombre de pila, estado, posición (solo en camino/en curso), ETA y comprobante.
create or replace function public.public_tracking(p_token text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when s.id is null then jsonb_build_object('found', false)
              when s.revoked_at is not null or s.expires_at < now() then jsonb_build_object('found', true, 'expired', true)
              else jsonb_build_object('found', true, 'expired', false,
                'company', co.name, 'client', c.name,
                'agent', split_part(coalesce(a.person_name, a.alias, ''), ' ', 1),
                'status', v.status, 'scheduled_at', v.scheduled_at, 'eta', v.eta,
                'checkin_at', v.checkin_at, 'checkout_at', v.checkout_at,
                'position', case when v.status in ('scheduled', 'in_progress') and l.ts > now() - interval '30 minutes'
                                 then jsonb_build_object('lat', l.lat, 'lon', l.lon, 'ts', l.ts) end,
                'destination', case when cp.id is not null then jsonb_build_object(
                                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end,
                'receipt', (select jsonb_build_object('ts', f.ts, 'files', f.files, 'intact', f.hash = private.form_hash(f))
                              from public.form_submission f where f.client_id = v.client_id and f.asset_id = v.asset_id
                               and v.checkin_at is not null and f.ts between v.checkin_at and coalesce(v.checkout_at, now())
                             order by f.ts desc limit 1))
         end
    from (select 1) one
    left join public.share_link s on s.token = p_token
    left join public.visit v on v.id = s.visit_id
    left join public.company co on co.id = v.company_id
    left join public.client c on c.id = v.client_id
    left join public.asset a on a.id = v.asset_id
    left join public.asset_live l on l.asset_id = v.asset_id
    left join public.control_point cp on cp.id = c.control_point_id
$$;

revoke execute on function public.form_receipt(uuid), public.route_candidates(uuid, date),
  public.route_plan_save(uuid, date, uuid[], timestamptz[], numeric, int, text, boolean),
  public.visit_share_create(uuid), public.public_tracking(text) from public;
grant execute on function public.form_receipt(uuid), public.route_candidates(uuid, date),
  public.route_plan_save(uuid, date, uuid[], timestamptz[], numeric, int, text, boolean),
  public.visit_share_create(uuid) to authenticated;
grant execute on function public.public_tracking(text) to anon, authenticated;
