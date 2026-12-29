-- AV-09 marca blanca · descarga de reportes por empresa.

-- Cada empresa descarga solo sus reportes (carpeta = company_id).
create policy reports_read on storage.objects for select to authenticated
  using (bucket_id = 'reports' and (public.is_super_admin()
         or (storage.foldername(name))[1] = public.current_company_id()::text));

-- Marca: company.settings.branding = {name, logo_url, accent, domain}.
create or replace function public.company_branding_set(p_branding jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare c uuid := public.current_company_id(); b jsonb;
begin
  if not (public.is_super_admin() or public.current_user_role() = 'admin') then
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

-- Marca por dominio para la pantalla de login (antes de iniciar sesión). Solo datos públicos.
create or replace function public.public_branding(p_host text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select (settings->'branding') - 'domain'::text from public.company
                    where active and settings->'branding'->>'domain' = lower(p_host) limit 1), '{}')
$$;

revoke execute on function public.company_branding_set(jsonb), public.public_branding(text) from public;
grant execute on function public.company_branding_set(jsonb) to authenticated;
grant execute on function public.public_branding(text) to anon, authenticated;
