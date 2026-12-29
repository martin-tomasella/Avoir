-- 0004 — Endurecimiento de RLS (P01).
-- Cierra: escalada a super_admin vía app_user_mod, alta/edición libre de device,
-- escritura directa en position/event/alarm, y escritura de anon en public.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- Rol del usuario actual (para políticas por rol).
create or replace function public.current_user_role() returns public.user_role
  language sql stable security definer set search_path = '' as $$
  select role from public.app_user where id = auth.uid() and active
$$;
revoke execute on function public.current_user_role() from public, anon;
grant execute on function public.current_user_role() to authenticated;

-- ── app_user: solo super_admin o admin de la misma empresa escriben ─────────
drop policy if exists app_user_mod on public.app_user;
create policy app_user_ins on public.app_user for insert to authenticated
  with check ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) = 'admin'));
create policy app_user_upd on public.app_user for update to authenticated
  using ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) = 'admin'))
  with check ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) = 'admin'));
create policy app_user_del on public.app_user for delete to authenticated
  using ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) = 'admin'));

-- Guard: nadie que no sea super_admin crea super_admins, cambia empresa ni su propio rol.
create or replace function private.app_user_guard() returns trigger
  language plpgsql set search_path = '' as $$
begin
  if current_user = 'authenticated' and not public.is_super_admin() then
    if new.role = 'super_admin' then
      raise exception 'forbidden: role' using errcode = '42501';
    end if;
    if tg_op = 'UPDATE' and new.company_id is distinct from old.company_id then
      raise exception 'forbidden: company' using errcode = '42501';
    end if;
    if tg_op = 'UPDATE' and new.id = auth.uid() and new.role is distinct from old.role then
      raise exception 'forbidden: own role' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;
create trigger app_user_guard before insert or update on public.app_user
  for each row execute function private.app_user_guard();

-- ── device: lectura por tenant; alta/baja solo super_admin; admin solo asigna activo ─
drop policy if exists device_tenant on public.device;
create policy device_sel on public.device for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy device_ins on public.device for insert to authenticated
  with check ((select public.is_super_admin()));
create policy device_del on public.device for delete to authenticated
  using ((select public.is_super_admin()));
create policy device_upd on public.device for update to authenticated
  using ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) in ('admin','subadmin')))
  with check ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) in ('admin','subadmin')));
revoke update on public.device from authenticated;
grant update (asset_id, active) on public.device to authenticated;

-- El activo asignado tiene que ser de la misma empresa que el device.
create or replace function private.device_guard() returns trigger
  language plpgsql set search_path = '' as $$
begin
  if new.asset_id is not null and new.asset_id is distinct from old.asset_id
     and not exists (select 1 from public.asset a where a.id = new.asset_id and a.company_id = new.company_id) then
    raise exception 'forbidden: asset of another company' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger device_guard before update on public.device
  for each row execute function private.device_guard();

-- ── position / event: solo lectura para usuarios (la escritura llega por funciones de ingesta) ─
drop policy if exists position_tenant on public.position;
create policy position_sel on public.position for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
revoke insert, update, delete, truncate on public.position from anon, authenticated;

drop policy if exists event_tenant on public.event;
create policy event_sel on public.event for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
revoke insert, update, delete, truncate on public.event from anon, authenticated;

-- ── alarm: lectura por tenant; operadores solo cambian estado/asignación ─────
drop policy if exists alarm_tenant on public.alarm;
create policy alarm_sel on public.alarm for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy alarm_upd on public.alarm for update to authenticated
  using ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) in ('admin','subadmin','operator')))
  with check ((select public.is_super_admin())
    or (company_id = (select public.current_company_id()) and (select public.current_user_role()) in ('admin','subadmin','operator')));
revoke insert, update, delete, truncate on public.alarm from anon, authenticated;
grant update (status, operator_id, assigned_at, closed_at, description) on public.alarm to authenticated;

-- ── anon no escribe nada en public; asset_live no es pública ────────────────
revoke select on public.asset_live from anon;
revoke insert, update, delete, truncate on all tables in schema public from anon;
alter default privileges in schema public revoke insert, update, delete, truncate on tables from anon;
