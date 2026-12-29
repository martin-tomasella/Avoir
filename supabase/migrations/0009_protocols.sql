-- 0009 — Protocolos de trackers como definiciones declarativas (DSL del colector),
-- homologación con casos dorados, tramas crudas/cuarentena y rol `collector`.
-- Flujo: borrador → assign_port (prueba: el colector solo loguea) → save_golden_report
-- → publish_version (homologado: el colector ingiere) → retirado.

-- ── Tablas ───────────────────────────────────────────────────────────────────
create table public.protocol (
  id                uuid primary key default gen_random_uuid(),
  name              text not null unique check (name ~ '^[a-z0-9_]{2,32}$'),
  status            text not null default 'borrador' check (status in ('borrador','prueba','homologado','retirado')),
  transport         text not null default 'tcp' check (transport in ('tcp','udp')),
  port              int unique check (port between 5000 and 5049),
  active_version_id uuid,
  retired_at        timestamptz,
  created_at        timestamptz not null default now(),
  check (status in ('borrador','retirado') or port is not null),
  check (status <> 'homologado' or active_version_id is not null)
);

create table public.protocol_version (
  id            uuid primary key default gen_random_uuid(),
  protocol_id   uuid not null references public.protocol(id),
  version       int not null check (version > 0),
  definition    jsonb not null check (jsonb_typeof(definition) = 'object'),
  spec_path     text,
  golden_report jsonb,
  created_by    uuid references public.app_user(id) default auth.uid(),
  created_at    timestamptz not null default now(),
  approved_by   uuid references public.app_user(id),
  approved_at   timestamptz,
  unique (protocol_id, version)
);
alter table public.protocol add constraint protocol_active_version_fk
  foreign key (active_version_id) references public.protocol_version(id);

-- Una versión aprobada es inmutable (lo que se homologó es lo que corre).
create or replace function private.protocol_version_frozen() returns trigger
  language plpgsql set search_path = '' as $$
begin
  if old.approved_at is not null then
    raise exception 'protocol_version_approved_is_immutable' using errcode = 'P0001';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
create trigger protocol_version_frozen before update or delete on public.protocol_version
  for each row execute function private.protocol_version_frozen();

create table public.test_case (
  id          uuid primary key default gen_random_uuid(),
  protocol_id uuid not null references public.protocol(id) on delete cascade,
  name        text not null,
  frame       bytea not null check (octet_length(frame) <= 4096),
  session     jsonb not null default '{}',
  expected    jsonb not null,
  approved_by uuid not null references public.app_user(id) default auth.uid(),
  created_at  timestamptz not null default now()
);
create index test_case_protocol_idx on public.test_case(protocol_id);

-- ponytail: sin particionar para el piloto; particionar por día si el volumen lo pide.
create table public.raw_frame (
  id          bigint generated always as identity primary key,
  frame       bytea not null check (octet_length(frame) <= 4096),
  received_at timestamptz not null default now(),
  protocol_id uuid references public.protocol(id) on delete set null,
  port        int,
  transport   text,
  remote_ip   inet,
  identifier  text,
  device_id   uuid references public.device(id) on delete set null,
  version_id  uuid references public.protocol_version(id) on delete set null,
  decoded     jsonb,
  error       text
);
create index raw_frame_quarantine_idx on public.raw_frame(identifier, received_at desc) where device_id is null;

-- Retención 30 días (si pg_cron está disponible; en Supabase lo está).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('raw_frame_retention', '17 4 * * *',
      $c$delete from public.raw_frame where received_at < now() - interval '30 days'$c$);
  end if;
end $$;

-- ── RLS y privilegios: solo super_admin; estados y aprobación solo vía funciones ─
alter table public.protocol enable row level security;
alter table public.protocol_version enable row level security;
alter table public.test_case enable row level security;
alter table public.raw_frame enable row level security;
create policy protocol_sa on public.protocol for all
  using ((select public.is_super_admin())) with check ((select public.is_super_admin()));
create policy protocol_version_sa on public.protocol_version for all
  using ((select public.is_super_admin())) with check ((select public.is_super_admin()));
create policy test_case_sa on public.test_case for all
  using ((select public.is_super_admin())) with check ((select public.is_super_admin()));
create policy raw_frame_sa on public.raw_frame for all
  using ((select public.is_super_admin())) with check ((select public.is_super_admin()));

revoke all on public.protocol, public.protocol_version, public.test_case, public.raw_frame from anon, authenticated;
-- port/active_version_id/approved_*/golden_report no se escriben directo (assign_port, save_golden_report, publish_version).
-- Sin delete en protocol: un puerto asignado no se libera nunca.
grant select, insert (name, transport), update (status, transport, retired_at) on public.protocol to authenticated;
grant select, insert (protocol_id, version, definition, spec_path), update (definition, spec_path), delete
  on public.protocol_version to authenticated;
grant select, insert (protocol_id, name, frame, session, expected), update (name, frame, session, expected), delete
  on public.test_case to authenticated;
grant select, delete on public.raw_frame to authenticated;

create view public.quarantine with (security_invoker = true) as
  select identifier, protocol_id, count(*) as frames,
         min(received_at) as first_seen, max(received_at) as last_seen,
         array_agg(distinct remote_ip) as ips
    from public.raw_frame
   where device_id is null and identifier is not null
   group by identifier, protocol_id;
revoke all on public.quarantine from anon;

-- ── Funciones de administración (super_admin) ────────────────────────────────
create or replace function public.assign_port(p_protocol uuid) returns int
  language plpgsql security definer set search_path = '' as $$
declare v int;
begin
  if not public.is_super_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select port into v from public.protocol where id = p_protocol for update;
  if not found then
    raise exception 'protocol_not_found' using errcode = '22023';
  end if;
  if v is null then
    -- Los protocolos no se borran, así que "nunca usado" = ningún protocolo lo tiene.
    select min(p) into v from generate_series(5000, 5049) p
     where not exists (select 1 from public.protocol x where x.port = p);
    if v is null then
      raise exception 'no_free_port' using errcode = 'P0001';
    end if;
  end if;
  update public.protocol set port = v, status = 'prueba', retired_at = null where id = p_protocol;
  return v;
end $$;

create or replace function public.save_golden_report(p_version uuid, p_report jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  if not public.is_super_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_report is null or jsonb_typeof(p_report) <> 'object' then
    raise exception 'bad_report' using errcode = '22023';
  end if;
  update public.protocol_version v
     set golden_report = p_report || jsonb_build_object(
           'def_hash', md5(v.definition::text),
           'cases', (select count(*) from public.test_case t where t.protocol_id = v.protocol_id),
           'saved_at', now())
   where v.id = p_version and v.approved_at is null
  returning v.golden_report into r;
  if r is null then
    raise exception 'version_not_found_or_approved' using errcode = '22023';
  end if;
  return r;
end $$;

create or replace function public.publish_version(p_version uuid) returns void
  language plpgsql security definer set search_path = '' as $$
declare v public.protocol_version; n int;
begin
  if not public.is_super_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select * into v from public.protocol_version where id = p_version for update;
  if not found or v.approved_at is not null then
    raise exception 'version_not_found_or_approved' using errcode = '22023';
  end if;
  select count(*) into n from public.test_case where protocol_id = v.protocol_id;
  if v.golden_report is null
     or v.golden_report->'fail' is distinct from '0'::jsonb
     or v.golden_report->>'def_hash' is distinct from md5(v.definition::text)
     or v.golden_report->'cases' is distinct from to_jsonb(n)
     or n < 1 then
    raise exception 'golden_report_invalid' using errcode = 'P0001';
  end if;
  update public.protocol_version set approved_by = auth.uid(), approved_at = now() where id = v.id;
  update public.protocol set active_version_id = v.id, status = 'homologado', retired_at = null
   where id = v.protocol_id;
end $$;

create or replace function public.assign_device(p_identifier text, p_company_id uuid, p_asset_id uuid, p_protocol_name text)
  returns uuid
  language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not public.is_super_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_identifier is null or length(p_identifier) not between 4 and 32
     or not exists (select 1 from public.protocol where name = p_protocol_name and status <> 'retirado')
     or (p_asset_id is not null and not exists (select 1 from public.asset where id = p_asset_id and company_id = p_company_id)) then
    raise exception 'bad_args' using errcode = '22023';
  end if;
  insert into public.device(company_id, asset_id, kind, identifier, protocol, active)
  values (p_company_id, p_asset_id, 'hardware', p_identifier, p_protocol_name, true)
  returning id into v;
  update public.raw_frame set device_id = v where identifier = p_identifier and device_id is null;  -- sale de cuarentena
  return v;
end $$;

revoke execute on function public.assign_port(uuid), public.save_golden_report(uuid, jsonb),
  public.publish_version(uuid), public.assign_device(text, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.assign_port(uuid), public.save_golden_report(uuid, jsonb),
  public.publish_version(uuid), public.assign_device(text, uuid, uuid, text) to authenticated;

-- ── Funciones del colector ───────────────────────────────────────────────────
-- p_frames: [{frame:"<hex>", received_at?, protocol_id?, port?, transport?, remote_ip?, identifier?, version_id?, decoded?, error?}]
create or replace function collector_api.log_frames(p_frames jsonb) returns int
  language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  if p_frames is null or jsonb_typeof(p_frames) <> 'array' or jsonb_array_length(p_frames) > 500 then
    raise exception 'bad_batch' using errcode = '22023';
  end if;
  insert into public.raw_frame(frame, received_at, protocol_id, port, transport, remote_ip, identifier, device_id, version_id, decoded, error)
  select decode(f->>'frame', 'hex'),
         coalesce(private.try_ts(f->>'received_at'), now()),
         (f->>'protocol_id')::uuid, (f->>'port')::int, f->>'transport', (f->>'remote_ip')::inet,
         left(f->>'identifier', 64),
         (select d.id from public.device d where d.identifier = f->>'identifier' and d.kind = 'hardware'),
         (f->>'version_id')::uuid,
         case when octet_length((f->'decoded')::text) <= 16384 then f->'decoded' end,
         left(f->>'error', 200)
    from jsonb_array_elements(p_frames) f;
  get diagnostics n = row_count;
  return n;
end $$;

-- Protocolos que el colector escucha: definición activa si está homologado, la última si está en prueba.
create or replace function collector_api.list_protocols() returns jsonb
  language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', p.id, 'name', p.name, 'status', p.status, 'transport', p.transport, 'port', p.port,
           'version_id', v.id, 'definition', v.definition) order by p.port), '[]'::jsonb)
    from public.protocol p
    join lateral (select * from public.protocol_version v
                   where v.protocol_id = p.id and (p.status <> 'homologado' or v.id = p.active_version_id)
                   order by v.version desc limit 1) v on true
   where p.status in ('prueba','homologado') and p.port is not null
$$;

drop function if exists collector_api.ingest_device(text, jsonb);
create or replace function collector_api.ingest_device(p_protocol uuid, p_identifier text, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare v uuid; r jsonb;
begin
  select d.id into v from public.device d
    join public.company c on c.id = d.company_id and c.active
    join public.protocol p on p.id = p_protocol and p.status = 'homologado' and p.name = d.protocol
   where d.identifier = p_identifier and d.kind = 'hardware' and d.active;
  if v is null then
    return jsonb_build_object('unknown', true);
  end if;
  r := private.ingest(v, p_msgs);
  perform private.log_ingest(v, 'tracker', r);  -- 0008
  return r;
end $$;

revoke execute on function collector_api.log_frames(jsonb), collector_api.list_protocols(),
  collector_api.ingest_device(uuid, text, jsonb) from public, anon, authenticated;

-- ── Rol del colector (la contraseña/login se configura fuera de la migración) ─
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'collector') then
    create role collector nologin noinherit nobypassrls;
  end if;
end $$;
alter role collector set statement_timeout = '5s';
alter role collector set search_path = '';
grant usage on schema collector_api to collector;
grant execute on function collector_api.log_frames(jsonb), collector_api.list_protocols(),
  collector_api.ingest_device(uuid, text, jsonb) to collector;

-- ── Pruebas de humo (correr a mano en el SQL editor; terminan en rollback) ───
-- Requiere un app_user super_admin y una company activa. Éxito = error 'SMOKE OK (rollback)'.
/*
do $$
declare
  sa uuid := (select id from public.app_user where role = 'super_admin' and active limit 1);
  co uuid := (select id from public.company where active limit 1);
  pr uuid; ve uuid; dv uuid; pt int; r jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', sa, 'role', 'authenticated')::text, true);
  insert into public.protocol(name) values ('smoke_gt06') returning id into pr;
  insert into public.protocol_version(protocol_id, version, definition) values (pr, 1, '{"framing":{}}') returning id into ve;

  pt := public.assign_port(pr);
  assert pt between 5000 and 5049 and (select status from public.protocol where id = pr) = 'prueba', 'assign_port';
  assert (select count(*) from jsonb_array_elements(collector_api.list_protocols()) e where (e->>'id')::uuid = pr) = 1, 'list prueba';

  -- sin casos → no publica
  perform public.save_golden_report(ve, '{"pass":0,"fail":0}');
  begin perform public.publish_version(ve); assert false, 'publicó sin casos';
  exception when sqlstate 'P0001' then null; end;

  insert into public.test_case(protocol_id, name, frame, expected) values (pr, 'login', '\x78780d01', '{}');
  -- reporte viejo (cases=0) → no publica
  begin perform public.publish_version(ve); assert false, 'publicó con reporte viejo';
  exception when sqlstate 'P0001' then null; end;
  -- fail>0 → no publica
  perform public.save_golden_report(ve, '{"pass":0,"fail":1}');
  begin perform public.publish_version(ve); assert false, 'publicó con fail';
  exception when sqlstate 'P0001' then null; end;
  -- definición cambiada después del reporte → no publica
  perform public.save_golden_report(ve, '{"pass":1,"fail":0}');
  update public.protocol_version set definition = '{"framing":{"x":1}}' where id = ve;
  begin perform public.publish_version(ve); assert false, 'publicó con def_hash viejo';
  exception when sqlstate 'P0001' then null; end;

  perform public.save_golden_report(ve, '{"pass":1,"fail":0}');
  perform public.publish_version(ve);
  assert (select status = 'homologado' and active_version_id = ve from public.protocol where id = pr), 'publish';
  begin update public.protocol_version set spec_path = 'x' where id = ve; assert false, 'versión aprobada mutable';
  exception when sqlstate 'P0001' then null; end;

  -- colector: IMEI desconocido → cuarentena; ingest responde unknown
  assert collector_api.log_frames(jsonb_build_array(
           jsonb_build_object('frame','787801','identifier','359000000000001','remote_ip','10.0.0.1','protocol_id',pr),
           jsonb_build_object('frame','78','protocol_id',pr))) = 2, 'log_frames';
  assert (collector_api.ingest_device(pr, '359000000000001', '[]')->>'unknown')::boolean, 'ingest unknown';
  assert exists (select 1 from public.quarantine where identifier = '359000000000001'), 'cuarentena';

  dv := public.assign_device('359000000000001', co, null, 'smoke_gt06');
  assert not exists (select 1 from public.quarantine where identifier = '359000000000001'), 'sale de cuarentena';
  r := collector_api.ingest_device(pr, '359000000000001',
         jsonb_build_array(jsonb_build_object('kind','position','ts',now(),'lat',-34.6,'lon',-58.4)));
  assert (r->>'pos')::int = 1, 'ingest homologado: ' || r;
  -- protocolo no homologado → unknown
  update public.protocol set status = 'prueba' where id = pr;
  assert (collector_api.ingest_device(pr, '359000000000001', '[]')->>'unknown')::boolean, 'ingest en prueba';

  -- rol collector: sus funciones sí, tablas no (el grant se revierte con el rollback)
  execute 'grant collector to ' || quote_ident(current_user);
  set local role collector;
  perform collector_api.list_protocols();
  begin perform count(*) from public.raw_frame; assert false, 'collector lee raw_frame';
  exception when insufficient_privilege then null; end;
  reset role;

  raise exception 'SMOKE OK (rollback)';
end $$;
*/
