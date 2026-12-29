-- 0006 — El device de la app queda vinculado a un activo para verse en el mapa (asset_live).
-- Reusa el activo del device app anterior del usuario; si no hay, crea uno con su nombre.
create or replace function public.register_app_device(p_install text) returns uuid
  language plpgsql security definer set search_path = '' as $$
declare
  u public.app_user; ex public.device; v uuid; a uuid;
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

  select d.asset_id into a from public.device d
   where d.user_id = u.id and d.kind = 'app' and d.asset_id is not null
   order by d.active desc, d.created_at desc limit 1;
  if a is null then
    insert into public.asset(company_id, alias, person_name)
    values (u.company_id, coalesce(u.full_name, u.email), coalesce(u.full_name, u.email))
    returning id into a;
  end if;

  update public.device set active = false
   where user_id = u.id and kind = 'app' and active and id is distinct from ex.id;
  if ex.id is not null then
    update public.device set active = true, asset_id = coalesce(asset_id, a) where id = ex.id;
    v := ex.id;
  else
    insert into public.device(company_id, asset_id, kind, identifier, protocol, user_id, active)
    values (u.company_id, a, 'app', p_install, 'app', u.id, true)
    returning id into v;
  end if;
  return v;
end $$;
revoke execute on function public.register_app_device(text) from public, anon;
grant execute on function public.register_app_device(text) to authenticated;
