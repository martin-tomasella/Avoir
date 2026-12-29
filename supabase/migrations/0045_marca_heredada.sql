-- 0045 — AV-09: subempresas que heredan la marca del revendedor, marca para la app móvil y remitente de los emails.
-- parent_id lo asigna solo super_admin (política company_mod).
alter table public.company add column parent_id uuid references public.company on delete set null,
  add constraint company_parent_distinta check (parent_id <> id);
create index company_parent_idx on public.company (parent_id) where parent_id is not null;

-- La marca propia; si no tiene, la del revendedor. Un solo nivel.
create or replace function private.company_brand(p_company uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(nullif(c.settings->'branding', '{}'), p.settings->'branding') - 'domain'
                     from public.company c left join public.company p on p.id = c.parent_id and p.active where c.id = p_company), '{}')
$$;

create or replace function public.my_branding() returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.company_brand(public.current_company_id())
$$;

-- Suma 'marca': el nombre con el que sale el email.
create or replace function public.notify_take(p_limit int default 50) returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    select id from public.notification where estado = 'pendiente' and next_attempt_at <= now()
     order by severidad desc, next_attempt_at limit p_limit for update skip locked
  ), upd as (
    update public.notification n set next_attempt_at = now() + interval '2 minutes', intentos = intentos + 1  -- reserva
      from due where n.id = due.id returning n.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'canal', u.canal, 'telefono', u.telefono, 'email', u.email,
           'plantilla', u.plantilla, 'titulo', u.titulo, 'detalle', u.detalle, 'url', u.url, 'empresa', c.name,
           'marca', private.company_brand(c.id)->>'name',
           'hora', to_char(u.ocurrido_at at time zone coalesce(c.timezone, 'America/Argentina/Buenos_Aires'), 'DD/MM HH24:MI'))), '[]')
    from upd u join public.company c on c.id = u.company_id
$$;

revoke execute on function private.company_brand(uuid), public.my_branding(), public.notify_take(int) from public, anon, authenticated;
grant execute on function public.my_branding() to authenticated;
grant execute on function public.notify_take(int) to service_role;
