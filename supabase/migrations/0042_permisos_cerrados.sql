-- 0042 — Permisos que fallan cerrados.
-- 1) Usuario o empresa inactivos no leen nada (antes solo se cortaba la escritura).
-- 2) Sin rol, `not (… null …)` daba null y el control no frenaba: ahora se exige `is not true`.
-- 3) `anon` solo ejecuta las funciones public_* (seguimiento, marca y encuesta) y no toca ninguna tabla propia.
-- 4) Un agente de campo no lee las tablas de su empresa: antes veía las posiciones de todos.
-- 5) Lo que se cree en adelante nace cerrado: cada función nueva necesita su grant explícito.

create or replace function public.current_company_id() returns uuid
language sql stable security definer set search_path to 'public' as $$
  select u.company_id from app_user u join company c on c.id = u.company_id and c.active
   where u.id = auth.uid() and u.active
$$;

create or replace function public.is_super_admin() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce((select role = 'super_admin' from app_user where id = auth.uid() and active), false)
$$;

create or replace function private.is_company_admin(p_company uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce(public.is_super_admin()
      or (p_company = public.current_company_id() and public.current_user_role() in ('admin', 'super_admin')), false)
$$;

create or replace function public.route_plan_save(p_asset uuid, p_day date, p_visits uuid[], p_etas timestamptz[], p_km numeric, p_minutes integer, p_polyline text, p_publish boolean)
returns uuid language plpgsql security definer set search_path to '' as $$
declare c uuid; rp uuid;
begin
  select company_id into c from public.asset where id = p_asset;
  if (public.is_super_admin() or (c = public.current_company_id()
          and public.current_user_role() in ('admin', 'subadmin', 'operator'))) is not true then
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

create or replace function public.visit_share_create(p_visit uuid) returns text
language plpgsql security definer set search_path to '' as $$
declare v public.visit; t text;
begin
  select * into v from public.visit where id = p_visit;
  if v.id is null or (public.is_super_admin() or (v.company_id = public.current_company_id()
      and public.current_user_role() in ('admin', 'subadmin', 'operator'))) is not true then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select token into t from public.share_link where visit_id = v.id and revoked_at is null and expires_at > now();
  if t is null then
    insert into public.share_link (company_id, visit_id, expires_at)
    values (v.company_id, v.id, greatest(now(), v.scheduled_at) + interval '24 hours') returning token into t;
  end if;
  return t;
end $$;

create or replace function public.company_branding_set(p_branding jsonb) returns void
language plpgsql security definer set search_path to '' as $$
declare c uuid := public.current_company_id(); b jsonb;
begin
  if (public.is_super_admin() or public.current_user_role() = 'admin') is not true then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  b := jsonb_strip_nulls(jsonb_build_object(
    'name', nullif(trim(p_branding->>'name'), ''),
    'logo_url', case when p_branding->>'logo_url' ~ '^https://' then p_branding->>'logo_url' end,
    'accent', case when p_branding->>'accent' ~ '^#[0-9a-fA-F]{6}$' then p_branding->>'accent' end,
    'domain', nullif(lower(trim(p_branding->>'domain')), '')));
  if b ? 'domain' and exists (select 1 from public.company where id <> c and settings->'branding'->>'domain' = b->>'domain') then
    raise exception 'Ese dominio ya lo usa otra empresa' using errcode = '23505';
  end if;
  update public.company set settings = jsonb_set(coalesce(settings, '{}'), '{branding}', b) where id = c;
end $$;

alter policy company_sel on public.company to authenticated;
alter policy company_mod on public.company to authenticated;
alter policy app_user_sel on public.app_user to authenticated;

revoke execute on function public.current_company_id(), public.is_super_admin(), public.form_receipt(uuid),
  public.route_candidates(uuid, date), public.visit_share_create(uuid), public.company_branding_set(jsonb),
  public.flota_resumen(timestamptz, timestamptz),
  public.route_plan_save(uuid, date, uuid[], timestamptz[], numeric, integer, text, boolean)
  from public, anon;

-- Avisa (sin fallar) por spatial_ref_sys y las vistas de PostGIS: son de supabase_admin.
revoke all on all tables in schema public from anon;

-- Un agente de campo trabaja por las funciones app_*: no lee las tablas de la empresa (posiciones, chats, clientes…).
do $$ declare t text; begin
  for t in select c.relname from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attname = 'company_id' and not a.attisdropped
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname <> 'app_user' loop
    execute format('create policy sin_agentes on public.%I as restrictive for all to authenticated
                      using ((select public.current_user_role()) is distinct from ''agent'')', t);
  end loop;
end $$;

alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke execute on functions from anon;
alter default privileges revoke execute on functions from public;
