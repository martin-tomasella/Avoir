-- 0008 — Log de ingesta: un registro por lote recibido (app o tracker), para validar el colector desde la web.
create table if not exists public.ingest_log (
  id         bigint generated always as identity primary key,
  company_id uuid not null,
  device_id  uuid not null,
  source     text not null check (source in ('app','tracker')),
  received   int not null default 0,
  pos        int not null default 0,
  evt        int not null default 0,
  rejected   int not null default 0,
  at         timestamptz not null default now()
);
create index if not exists ingest_log_company_at_idx on public.ingest_log(company_id, at desc);
create index if not exists ingest_log_device_at_idx on public.ingest_log(device_id, at desc);
alter table public.ingest_log enable row level security;
create policy ingest_log_sel on public.ingest_log for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
revoke all on public.ingest_log from anon;
revoke insert, update, delete, truncate on public.ingest_log from authenticated;

-- ponytail: sin job de retención; borrar >30 días cuando pg_cron esté activo (0009).
create or replace function private.log_ingest(p_device uuid, p_source text, p_res jsonb) returns void
  language sql security definer set search_path = '' as $$
  insert into public.ingest_log(company_id, device_id, source, received, pos, evt, rejected)
  select d.company_id, d.id, p_source,
         coalesce((p_res->>'received')::int, 0), coalesce((p_res->>'pos')::int, 0),
         coalesce((p_res->>'evt')::int, 0), coalesce((p_res->>'rejected')::int, 0)
    from public.device d where d.id = p_device and not coalesce((p_res->>'unknown')::boolean, false)
$$;
revoke execute on function private.log_ingest(uuid, text, jsonb) from public, anon, authenticated;

create or replace function public.ingest_app(p_install text, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare v uuid; r jsonb;
begin
  select d.id into v
    from public.device d
    join public.app_user u on u.id = d.user_id and u.active
    join public.company c on c.id = d.company_id and c.active
   where d.user_id = auth.uid() and d.kind = 'app' and d.identifier = p_install and d.active;
  if v is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  r := private.ingest(v, p_msgs);
  perform private.log_ingest(v, 'app', r);
  return r;
end $$;
revoke execute on function public.ingest_app(text, jsonb) from public, anon;
grant execute on function public.ingest_app(text, jsonb) to authenticated;

create or replace function collector_api.ingest_device(p_identifier text, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare v uuid; r jsonb;
begin
  select d.id into v from public.device d join public.company c on c.id = d.company_id and c.active
   where d.identifier = p_identifier and d.kind = 'hardware' and d.active;
  if v is null then
    return jsonb_build_object('unknown', true);
  end if;
  r := private.ingest(v, p_msgs);
  perform private.log_ingest(v, 'tracker', r);
  return r;
end $$;
revoke execute on function collector_api.ingest_device(text, jsonb) from public, anon, authenticated;
