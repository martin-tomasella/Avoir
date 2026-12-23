-- NC-02 / AV-08: API pública con claves por empresa y webhooks salientes firmados.
-- Las lecturas de la API van por funciones api_* que solo puede ejecutar service_role (la Edge Function api-v1);
-- la empresa sale de la clave, nunca del pedido.

-- ───────────── Claves de API ─────────────
create table public.api_key (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references public.company on delete cascade,
  name          text not null check (length(name) between 2 and 60),
  prefix        text not null,                       -- visible: av_live_xxxxxx
  key_hash      text not null unique,                -- sha256 hex de la clave completa
  created_by    uuid default auth.uid(),
  created_at    timestamptz not null default now(),
  last_used_at  timestamptz,
  revoked_at    timestamptz,
  window_start  timestamptz not null default now(),  -- límite: 60 pedidos por minuto
  window_count  int not null default 0
);
create index api_key_company_idx on public.api_key (company_id);

-- ───────────── Webhooks ─────────────
create table public.webhook_subscription (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  url         text not null check (url ~ '^https://'),
  events      text[] not null check (events <@ array['alarm.created','alarm.closed','visit.completed','form.submitted','workday.started','workday.ended','task.completed']::text[] and cardinality(events) > 0),
  secret      text not null default encode(extensions.gen_random_bytes(24), 'hex'),
  active      boolean not null default true,
  created_at  timestamptz not null default now()
);
create index webhook_subscription_company_idx on public.webhook_subscription (company_id);

create table public.webhook_delivery (
  id              bigint generated always as identity primary key,
  company_id      uuid not null references public.company on delete cascade,
  subscription_id uuid not null references public.webhook_subscription on delete cascade,
  event           text not null,
  payload         jsonb not null,
  status          text not null default 'pending' check (status in ('pending','ok','failed','dead')),
  attempt         int not null default 0,
  next_attempt_at timestamptz not null default now(),
  response_code   int,
  response_body   text,
  created_at      timestamptz not null default now(),
  sent_at         timestamptz
);
create index webhook_delivery_due_idx on public.webhook_delivery (next_attempt_at) where status in ('pending','failed');
create index webhook_delivery_sub_idx on public.webhook_delivery (subscription_id, created_at desc);

-- ───────────── RLS: solo administradores de la empresa ─────────────
create or replace function private.is_company_admin(p_company uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_super_admin()
      or (p_company = public.current_company_id() and public.current_user_role() in ('admin', 'super_admin'))
$$;

alter table public.api_key enable row level security;
alter table public.webhook_subscription enable row level security;
alter table public.webhook_delivery enable row level security;

create policy api_key_sel on public.api_key for select to authenticated using ((select private.is_company_admin(company_id)));
create policy webhook_sub_sel on public.webhook_subscription for select to authenticated using ((select private.is_company_admin(company_id)));
create policy webhook_sub_upd on public.webhook_subscription for update to authenticated
  using ((select private.is_company_admin(company_id))) with check ((select private.is_company_admin(company_id)));
create policy webhook_sub_del on public.webhook_subscription for delete to authenticated using ((select private.is_company_admin(company_id)));
create policy webhook_del_sel on public.webhook_delivery for select to authenticated using ((select private.is_company_admin(company_id)));

grant select (id, company_id, name, prefix, created_by, created_at, last_used_at, revoked_at) on public.api_key to authenticated;
grant select, update (url, events, active), delete on public.webhook_subscription to authenticated;
grant select on public.webhook_delivery to authenticated;

-- ───────────── Gestión desde la web ─────────────
-- Devuelve la clave completa una sola vez.
create or replace function public.api_key_create(p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c uuid := public.current_company_id(); k text; r public.api_key;
begin
  if not private.is_company_admin(c) then raise exception 'forbidden' using errcode = '42501'; end if;
  k := 'av_live_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.api_key (company_id, name, prefix, key_hash)
  values (c, trim(p_name), left(k, 14), encode(extensions.digest(k, 'sha256'), 'hex')) returning * into r;
  return jsonb_build_object('id', r.id, 'name', r.name, 'prefix', r.prefix, 'key', k);
end $$;

create or replace function public.api_key_revoke(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.api_key set revoked_at = now()
   where id = p_id and revoked_at is null and private.is_company_admin(company_id);
  if not found then raise exception 'not found' using errcode = '42501'; end if;
end $$;

create or replace function public.webhook_create(p_url text, p_events text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c uuid := public.current_company_id(); r public.webhook_subscription;
begin
  if not private.is_company_admin(c) then raise exception 'forbidden' using errcode = '42501'; end if;
  insert into public.webhook_subscription (company_id, url, events) values (c, trim(p_url), p_events) returning * into r;
  return jsonb_build_object('id', r.id, 'secret', r.secret);
end $$;

-- Reenvío manual de una entrega.
create or replace function public.webhook_retry(p_delivery bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.webhook_delivery set status = 'pending', next_attempt_at = now()
   where id = p_delivery and private.is_company_admin(company_id);
  if not found then raise exception 'not found' using errcode = '42501'; end if;
end $$;

-- ───────────── Emisión de eventos ─────────────
create or replace function private.emit_webhook(p_company uuid, p_event text, p_data jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.webhook_delivery (company_id, subscription_id, event, payload)
  select s.company_id, s.id, p_event,
         jsonb_build_object('id', gen_random_uuid(), 'event', p_event, 'occurred_at', now(), 'data', p_data)
    from public.webhook_subscription s
   where s.company_id = p_company and s.active and p_event = any (s.events)
$$;

create or replace function private.webhook_on_alarm() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    perform private.emit_webhook(new.company_id, 'alarm.created', jsonb_build_object(
      'alarm_id', new.id, 'type', new.type, 'description', new.description, 'asset_id', new.asset_id,
      'device_id', new.device_id, 'event_ts', new.event_ts));
  elsif new.status = 'closed' and old.status <> 'closed' then
    perform private.emit_webhook(new.company_id, 'alarm.closed', jsonb_build_object(
      'alarm_id', new.id, 'type', new.type, 'asset_id', new.asset_id, 'closed_at', coalesce(new.closed_at, now())));
  end if;
  return null;
end $$;
create trigger alarm_webhook after insert or update of status on public.alarm
  for each row execute function private.webhook_on_alarm();

create or replace function private.webhook_on_visit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    perform private.emit_webhook(new.company_id, 'visit.completed', jsonb_build_object(
      'visit_id', new.id, 'client_id', new.client_id, 'asset_id', new.asset_id,
      'checkin_at', new.checkin_at, 'checkout_at', new.checkout_at, 'notes', new.notes));
  end if;
  return null;
end $$;
create trigger visit_webhook after update of status on public.visit
  for each row execute function private.webhook_on_visit();

create or replace function private.webhook_on_task() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    perform private.emit_webhook(new.company_id, 'task.completed', jsonb_build_object(
      'task_id', new.id, 'number', new.number, 'title', new.title, 'asset_id', new.asset_id,
      'started_at', new.started_at, 'finished_at', new.finished_at, 'notes', new.notes));
  end if;
  return null;
end $$;
create trigger task_webhook after update of status on public.task
  for each row execute function private.webhook_on_task();

create or replace function private.webhook_on_form() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.emit_webhook(new.company_id, 'form.submitted', jsonb_build_object(
    'submission_id', new.id, 'template_id', new.template_id, 'asset_id', new.asset_id, 'client_id', new.client_id,
    'task_id', new.task_id, 'ts', new.ts, 'data', new.data));
  return null;
end $$;
create trigger form_webhook after insert on public.form_submission
  for each row execute function private.webhook_on_form();

create or replace function private.webhook_on_event() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.type in ('shift_start', 'shift_end') then
    perform private.emit_webhook(new.company_id,
      case new.type when 'shift_start' then 'workday.started' else 'workday.ended' end,
      jsonb_build_object('asset_id', new.asset_id, 'device_id', new.device_id, 'ts', new.ts));
  end if;
  return null;
end $$;
create trigger event_webhook after insert on public.event
  for each row execute function private.webhook_on_event();

-- ───────────── Funciones de la API (solo service_role) ─────────────
-- Valida la clave, aplica el límite por minuto y devuelve la empresa. NULL = clave inválida o revocada.
create or replace function public.api_auth(p_key_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.api_key;
begin
  update public.api_key set
    window_count = case when window_start < now() - interval '1 minute' then 1 else window_count + 1 end,
    window_start = case when window_start < now() - interval '1 minute' then now() else window_start end,
    last_used_at = now()
  where key_hash = p_key_hash and revoked_at is null
  returning * into r;
  if not found then return null; end if;
  return jsonb_build_object('company_id', r.company_id, 'allowed', r.window_count <= 60,
    'retry_after', greatest(1, ceil(extract(epoch from (r.window_start + interval '1 minute' - now())))::int));
end $$;

create or replace function public.api_assets(p_company uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'alias', a.alias, 'person_name', a.person_name,
           'role', a.cargo, 'phone', a.phone, 'group', g.name, 'active', a.active) order by a.alias), '[]')
    from public.asset a left join public."group" g on g.id = a.group_id
   where a.company_id = p_company
$$;

create or replace function public.api_positions_last(p_company uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('asset_id', l.asset_id, 'alias', l.alias, 'ts', l.ts,
           'lat', l.lat, 'lon', l.lon, 'speed', l.speed) order by l.alias), '[]')
    from public.asset_live l
   where l.company_id = p_company and l.ts is not null
$$;

create or replace function public.api_visits(p_company uuid, p_day date) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'scheduled_at', v.scheduled_at, 'status', v.status,
           'asset_id', v.asset_id, 'client', jsonb_build_object('id', c.id, 'name', c.name, 'address', c.address),
           'checkin_at', v.checkin_at, 'checkout_at', v.checkout_at, 'notes', v.notes) order by v.scheduled_at), '[]')
    from public.visit v left join public.client c on c.id = v.client_id
    join public.company co on co.id = v.company_id
   where v.company_id = p_company
     and (v.scheduled_at at time zone coalesce(co.timezone, 'America/Argentina/Buenos_Aires'))::date = p_day
$$;

create or replace function public.api_tasks(p_company uuid, p_status text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'number', t.number, 'title', t.title, 'status', t.status,
           'priority', t.priority, 'asset_id', t.asset_id, 'scheduled_at', t.scheduled_at,
           'started_at', t.started_at, 'finished_at', t.finished_at) order by t.created_at desc), '[]')
    from (select * from public.task
           where company_id = p_company and (p_status is null or status::text = p_status)
           order by created_at desc limit 500) t
$$;

create or replace function public.api_alarms(p_company uuid, p_since timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'type', a.type, 'status', a.status, 'description', a.description,
           'asset_id', a.asset_id, 'event_ts', a.event_ts, 'closed_at', a.closed_at, 'hits', a.hits) order by a.event_ts desc), '[]')
    from (select * from public.alarm where company_id = p_company and event_ts >= p_since
           order by event_ts desc limit 500) a
$$;

create or replace function public.api_form_submissions(p_company uuid, p_since timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'template_id', f.template_id, 'asset_id', f.asset_id,
           'client_id', f.client_id, 'task_id', f.task_id, 'ts', f.ts, 'data', f.data, 'files', f.files) order by f.ts desc), '[]')
    from (select * from public.form_submission where company_id = p_company and ts >= p_since
           order by ts desc limit 500) f
$$;

-- Entregas vencidas para el despachador (las toma y las marca para no duplicar).
create or replace function public.webhook_take_due(p_limit int default 50) returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    select d.id from public.webhook_delivery d
     where d.status in ('pending', 'failed') and d.next_attempt_at <= now()
     order by d.next_attempt_at limit p_limit for update skip locked
  ), upd as (
    update public.webhook_delivery d set next_attempt_at = now() + interval '5 minutes'  -- reserva
      from due where d.id = due.id
    returning d.id, d.subscription_id, d.event, d.payload, d.attempt
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'event', u.event, 'payload', u.payload, 'attempt', u.attempt,
           'url', s.url, 'secret', s.secret)), '[]')
    from upd u join public.webhook_subscription s on s.id = u.subscription_id
$$;

-- Resultado de un envío. Reintentos: 1 min, 5 min, 30 min, 2 h; después 'dead' y la suscripción se pausa.
create or replace function public.webhook_mark(p_id bigint, p_ok boolean, p_code int, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.webhook_delivery; delays interval[] := array['1 minute','5 minutes','30 minutes','2 hours']::interval[];
begin
  select * into d from public.webhook_delivery where id = p_id;
  if p_ok then
    update public.webhook_delivery set status = 'ok', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500), sent_at = now() where id = p_id;
  elsif d.attempt + 1 > cardinality(delays) then
    update public.webhook_delivery set status = 'dead', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500) where id = p_id;
    update public.webhook_subscription set active = false where id = d.subscription_id;
  else
    update public.webhook_delivery set status = 'failed', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500), next_attempt_at = now() + delays[d.attempt + 1] where id = p_id;
  end if;
end $$;

revoke execute on function public.api_auth(text), public.api_assets(uuid), public.api_positions_last(uuid),
  public.api_visits(uuid, date), public.api_tasks(uuid, text), public.api_alarms(uuid, timestamptz),
  public.api_form_submissions(uuid, timestamptz), public.webhook_take_due(int), public.webhook_mark(bigint, boolean, int, text)
  from public, anon, authenticated;
grant execute on function public.api_auth(text), public.api_assets(uuid), public.api_positions_last(uuid),
  public.api_visits(uuid, date), public.api_tasks(uuid, text), public.api_alarms(uuid, timestamptz),
  public.api_form_submissions(uuid, timestamptz), public.webhook_take_due(int), public.webhook_mark(bigint, boolean, int, text)
  to service_role;
revoke execute on function public.api_key_create(text), public.api_key_revoke(uuid), public.webhook_create(text, text[]),
  public.webhook_retry(bigint) from public, anon;
grant execute on function public.api_key_create(text), public.api_key_revoke(uuid), public.webhook_create(text, text[]),
  public.webhook_retry(bigint) to authenticated;
