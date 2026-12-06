-- 0014 — Módulos de la web que faltaban respecto de GeoGestión/Smart2Go:
-- asistencia (revisión de pedidos de ausencia), clientes y carteras, visitas,
-- productos y pedidos, oportunidades (CRM) y mensajes.
-- RLS: leer = empresa; escribir = admin/subadmin/operator (equipo de oficina).

create table if not exists public.portfolio (            -- cartera de clientes
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.company(id) on delete cascade,
  name       text not null,
  asset_id   uuid references public.asset(id) on delete set null,  -- responsable en campo
  created_at timestamptz not null default now()
);

create table if not exists public.client (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references public.company(id) on delete cascade,
  name             text not null,
  tax_id           text,
  contact          text,
  phone            text,
  email            text,
  address          text,
  portfolio_id     uuid references public.portfolio(id) on delete set null,
  control_point_id uuid references public.control_point(id) on delete set null,  -- ubicación y radio de llegada
  notes            text,
  active           boolean not null default true,
  created_at       timestamptz not null default now()
);

create table if not exists public.visit (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references public.company(id) on delete cascade,
  client_id    uuid references public.client(id) on delete cascade,
  asset_id     uuid references public.asset(id) on delete set null,
  scheduled_at timestamptz not null,
  status       text not null default 'scheduled' check (status in ('scheduled','in_progress','done','missed','cancelled')),
  checkin_at   timestamptz,
  checkout_at  timestamptz,
  notes        text,
  created_at   timestamptz not null default now()
);

create table if not exists public.product (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.company(id) on delete cascade,
  sku        text,
  name       text not null,
  unit       text not null default 'u',
  price      numeric(14,2) not null default 0 check (price >= 0),
  stock      numeric(14,2) not null default 0,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.sales_order (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.company(id) on delete cascade,
  client_id  uuid references public.client(id) on delete set null,
  asset_id   uuid references public.asset(id) on delete set null,
  status     text not null default 'draft' check (status in ('draft','confirmed','delivered','cancelled')),
  notes      text,
  created_at timestamptz not null default now()
);

create table if not exists public.sales_order_item (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.company(id) on delete cascade,
  order_id   uuid not null references public.sales_order(id) on delete cascade,
  product_id uuid references public.product(id) on delete set null,
  qty        numeric(14,2) not null check (qty > 0),
  price      numeric(14,2) not null check (price >= 0)
);

create table if not exists public.opportunity (
  id             uuid primary key default gen_random_uuid(),
  company_id     uuid not null references public.company(id) on delete cascade,
  client_id      uuid references public.client(id) on delete set null,
  asset_id       uuid references public.asset(id) on delete set null,
  title          text not null,
  amount         numeric(14,2),
  stage          text not null default 'lead' check (stage in ('lead','qualified','proposal','won','lost')),
  expected_close date,
  notes          text,
  created_at     timestamptz not null default now()
);

-- Mensajes: asset_id = conversación con ese activo; null = aviso para todos.
create table if not exists public.message (
  id         bigserial primary key,
  company_id uuid not null references public.company(id) on delete cascade,
  asset_id   uuid references public.asset(id) on delete cascade,
  from_user  uuid default auth.uid() references public.app_user(id) on delete set null,  -- null = lo escribió el agente desde la app
  body       text not null check (length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at    timestamptz
);

-- Revisión de pedidos de ausencia que manda la app (event.type = 'absence_request').
create table if not exists public.event_review (
  event_id     bigint primary key references public.event(id) on delete cascade,
  company_id   uuid not null references public.company(id) on delete cascade,
  status       text not null check (status in ('approved','rejected')),
  exception_id uuid references public.schedule_exception(id) on delete set null,
  reviewed_by  uuid default auth.uid() references public.app_user(id) on delete set null,
  reviewed_at  timestamptz not null default now()
);

create index if not exists client_company_idx on public.client(company_id, name);
create index if not exists visit_company_idx on public.visit(company_id, scheduled_at);
create index if not exists visit_asset_idx on public.visit(asset_id, scheduled_at);
create index if not exists sales_order_company_idx on public.sales_order(company_id, created_at desc);
create index if not exists sales_order_item_order_idx on public.sales_order_item(order_id);
create index if not exists opportunity_company_idx on public.opportunity(company_id, stage);
create index if not exists message_thread_idx on public.message(company_id, asset_id, created_at desc);

do $$
declare t text;
begin
  foreach t in array array['portfolio','client','visit','product','sales_order','sales_order_item','opportunity','message','event_review'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($f$create policy %1$s_sel on public.%1$I for select to authenticated
      using ((select public.is_super_admin()) or company_id = (select public.current_company_id()))$f$, t);
    execute format($f$create policy %1$s_write on public.%1$I for all to authenticated
      using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
             and (select public.current_user_role()) in ('admin','subadmin','operator')))
      with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
             and (select public.current_user_role()) in ('admin','subadmin','operator')))$f$, t);
  end loop;
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'message') then
    alter publication supabase_realtime add table public.message;
  end if;
end $$;

-- ── App: mensajes del agente (lee su conversación + avisos; escribe en la suya) ──
create or replace function public.app_messages() returns jsonb
  language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'body', m.body, 'ts', m.created_at,
                     'mine', m.from_user is null and m.asset_id = a, 'broadcast', m.asset_id is null) order by m.created_at)
      from (select * from public.message
             where company_id = (select company_id from public.asset where id = a)
               and (asset_id = a or asset_id is null)
             order by created_at desc limit 200) m), '[]'::jsonb);
end $$;

create or replace function public.app_send_message(p_body text) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); v bigint;
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.message(company_id, asset_id, from_user, body)
  values ((select company_id from public.asset where id = a), a, null, left(trim(p_body), 2000))
  returning id into v;
  return jsonb_build_object('id', v);
end $$;

-- ── App: visitas del agente ──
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
             'client', jsonb_build_object('id', c.id, 'name', c.name, 'address', c.address, 'phone', c.phone),
             'place', case when cp.id is not null then jsonb_build_object('name', cp.name, 'radius_m', cp.radius_m,
                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end)
             order by v.scheduled_at)
      from public.visit v
      left join public.client c on c.id = v.client_id
      left join public.control_point cp on cp.id = c.control_point_id
     where v.asset_id = a and v.status in ('scheduled','in_progress')
       and v.scheduled_at < now() + interval '7 days'), '[]'::jsonb);
end $$;

create or replace function public.app_visit_set_status(p_visit uuid, p_status text, p_notes text default null) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status not in ('in_progress','done') then
    raise exception 'bad_status' using errcode = '22023';
  end if;
  update public.visit set
    status = p_status,
    checkin_at = coalesce(checkin_at, now()),
    checkout_at = case when p_status = 'done' then now() else checkout_at end,
    notes = coalesce(left(p_notes, 2000), notes)
  where id = p_visit and asset_id = a and status in ('scheduled','in_progress');
  if not found then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return jsonb_build_object('id', p_visit, 'status', p_status);
end $$;

do $$
declare f text;
begin
  foreach f in array array['app_messages()','app_send_message(text)','app_my_visits()','app_visit_set_status(uuid,text,text)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
