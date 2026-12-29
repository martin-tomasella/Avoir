-- 0053 — NC-01: otros productos (Theron, FlotaVisor) mandan avisos por la API: POST /v1/notifications.
-- La clave necesita permiso explícito: las que ya existen y las nuevas nacen sin él. Solo llega a los contactos
-- de aviso cargados en la empresa; quien llama no elige destinatarios.
alter table public.api_key add column can_notify boolean not null default false;
grant select (can_notify) on public.api_key to authenticated;

drop function public.api_key_create(text);
create function public.api_key_create(p_name text, p_can_notify boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c uuid := public.current_company_id(); k text; r public.api_key;
begin
  if not private.is_company_admin(c) then raise exception 'forbidden' using errcode = '42501'; end if;
  k := 'av_live_' || encode(extensions.gen_random_bytes(24), 'hex');
  insert into public.api_key (company_id, name, prefix, key_hash, can_notify)
  values (c, trim(p_name), left(k, 14), encode(extensions.digest(k, 'sha256'), 'hex'), coalesce(p_can_notify, false)) returning * into r;
  return jsonb_build_object('id', r.id, 'name', r.name, 'prefix', r.prefix, 'key', k);
end $$;

-- Una empresa inactiva tampoco usa la API (antes solo se cortaba la web).
create or replace function public.api_auth(p_key_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.api_key;
begin
  update public.api_key set
    window_count = case when window_start < now() - interval '1 minute' then 1 else window_count + 1 end,
    window_start = case when window_start < now() - interval '1 minute' then now() else window_start end,
    last_used_at = now()
  where key_hash = p_key_hash and revoked_at is null
    and exists (select 1 from public.company c where c.id = company_id and c.active)
  returning * into r;
  if not found then return null; end if;
  return jsonb_build_object('company_id', r.company_id, 'allowed', r.window_count <= 60, 'can_notify', r.can_notify,
    'retry_after', greatest(1, ceil(extract(epoch from (r.window_start + interval '1 minute' - now())))::int));
end $$;

-- p: {producto, tipo, severidad, titulo, detalle, clave, url, ocurrido_at}. Devuelve cuántos contactos lo van a recibir.
create function public.api_notify(p_company uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_prod text := p->>'producto'; v_tipo text := coalesce(p->>'tipo', 'alarma'); v_tit text := trim(p->>'titulo');
        v_clave text; v_sev int; n int;
begin
  if v_prod is null or v_prod !~ '^[a-z0-9_-]{2,30}$' or v_prod = 'avoir' then
    raise exception 'producto requerido (minúsculas, 2 a 30)' using errcode = '22023'; end if;
  if v_tipo not in ('alarma', 'normalizacion', 'llegada', 'vencimiento', 'panico', 'reporte') then
    raise exception 'tipo inválido' using errcode = '22023'; end if;
  if coalesce(p->>'severidad', '2') !~ '^[123]$' then raise exception 'severidad: 1, 2 o 3' using errcode = '22023'; end if;
  v_sev := coalesce(p->>'severidad', '2')::int;
  if coalesce(length(v_tit), 0) not between 1 and 200 then raise exception 'titulo requerido (máx. 200)' using errcode = '22023'; end if;
  if coalesce(length(p->>'clave'), 0) not between 1 and 200 then raise exception 'clave requerida (máx. 200): qué cosa avisa, para no repetir' using errcode = '22023'; end if;
  if p->>'url' is not null and (p->>'url' !~ '^https://' or length(p->>'url') > 500) then raise exception 'url tiene que ser https' using errcode = '22023'; end if;
  v_clave := v_prod || ':' || (p->>'clave');
  -- Tope por si el otro sistema entra en bucle: los urgentes no tienen antirrebote y cada WhatsApp cuesta.
  if (select count(*) from public.notification where company_id = p_company and producto <> 'avoir' and created_at > now() - interval '1 hour') >= 200 then
    raise exception 'más de 200 avisos externos en una hora' using errcode = '54000';
  end if;
  n := private.notify(p_company, v_tipo, v_sev, v_tit, left(p->>'detalle', 1000), v_clave, p->>'url',
                      least(coalesce(nullif(p->>'ocurrido_at', '')::timestamptz, now()), now()));
  update public.notification set producto = v_prod where company_id = p_company and clave = v_clave and created_at = now();
  return jsonb_build_object('contactos', n);
end $$;

revoke execute on function public.api_key_create(text, boolean), public.api_auth(text), public.api_notify(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.api_key_create(text, boolean) to authenticated;
grant execute on function public.api_auth(text), public.api_notify(uuid, jsonb) to service_role;
