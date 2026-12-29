-- 0037 — AV-03 Aviso al cliente final: "en camino" con link y ETA, "llegó" y encuesta de 1 a 5.
-- Apagado hasta que cada empresa lo active: escribe a personas que no usan Avoir. company.settings.avisos_cliente = {activo, encuesta}.
alter table public.visit add column client_notified_at timestamptz,
  add column rating int check (rating between 1 and 5), add column rating_comment text check (length(rating_comment) <= 500), add column rated_at timestamptz;

-- Teléfono como lo carga la gente → formato internacional; null si no se puede interpretar. Argentina: saca 0 y 15, agrega 9.
create or replace function private.phone_e164(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare d text := regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'); plus boolean := trim(coalesce(p, '')) like '+%';
begin
  if plus and d not like '54%' then return case when length(d) between 8 and 15 then '+' || d end; end if;
  if d like '54%' and length(d) > 10 then d := substr(d, 3); end if;
  if d like '9%' and length(d) = 11 then d := substr(d, 2); end if;
  d := regexp_replace(d, '^0', '');
  if length(d) = 12 then d := regexp_replace(d, '^(11|[23][0-9]{2,3})15', '\1'); end if;  -- 11 15 2233-4455
  return case when d ~ '^(11|[23])[0-9]+$' and length(d) = 10 then '+549' || d end;
end $$;

create or replace function private.share_token(p_visit uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.visit; t text;
begin
  select token into t from public.share_link where visit_id = p_visit and revoked_at is null and expires_at > now() limit 1;
  if t is null then
    select * into v from public.visit where id = p_visit;
    insert into public.share_link (company_id, visit_id, expires_at) values (v.company_id, v.id, greatest(now(), v.scheduled_at) + interval '24 hours') returning token into t;
  end if;
  return t;
end $$;

create or replace function private.notify_client(p_visit uuid, p_kind text) returns void
language plpgsql security definer set search_path = '' as $$
declare v record; url text; cfg jsonb;
begin
  select x.id, x.company_id, x.eta, x.eta_checked_at, c.name, c.phone, c.email, co.name empresa, co.settings, coalesce(co.timezone, 'America/Argentina/Buenos_Aires') tz,
         coalesce(nullif(split_part(coalesce(a.person_name, a.alias, ''), ' ', 1), ''), 'El técnico') quien
    into v from public.visit x join public.company co on co.id = x.company_id join public.client c on c.id = x.client_id
    left join public.asset a on a.id = x.asset_id where x.id = p_visit;
  cfg := v.settings->'avisos_cliente';
  if (cfg->>'activo')::boolean is not true or (p_kind = 'encuesta' and (cfg->>'encuesta')::boolean is not true) then return; end if;
  url := 'https://avoir-seven.vercel.app/#/s/' || private.share_token(p_visit);
  perform private.notify(v.company_id, 'llegada', 2,
    case p_kind when 'en_camino' then v.quien || ' va en camino' when 'llego' then v.quien || ' llegó' else '¿Cómo te atendimos?' end,
    case p_kind when 'en_camino' then concat_ws(' ', case when v.eta > now() then 'Llega cerca de las ' || to_char(v.eta at time zone v.tz, 'HH24:MI') || '.' end, 'Seguilo acá: ' || url)
                when 'llego' then 'Ya está en tu dirección.' else 'Calificá la visita de 1 a 5: ' || url end,
    'cliente:' || p_kind || ':' || p_visit, url, now(),
    jsonb_build_array(jsonb_build_object('nombre', v.name, 'telefono', private.phone_e164(v.phone), 'email', nullif(trim(v.email), ''))),
    'visita_' || p_kind);
exception when others then raise warning 'notify_client: %', sqlerrm; -- avisar nunca frena la visita
end $$;

create or replace function private.visit_notify_client() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'in_progress' and old.status = 'scheduled' then perform private.notify_client(new.id, 'llego');
  elsif new.status = 'done' and old.status is distinct from 'done' then perform private.notify_client(new.id, 'encuesta');
  end if;
  return null;
end $$;
create trigger visit_client after update of status on public.visit for each row execute function private.visit_notify_client();

-- El primer aviso espera al primer cálculo de ETA (segundos después de salir), así sale con la hora.
create or replace function public.eta_set(p_visit uuid, p_seconds int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.visit set eta = now() + make_interval(secs => p_seconds) where id = p_visit and status = 'scheduled' and p_seconds is not null;
  update public.visit set client_notified_at = now() where id = p_visit and status = 'scheduled' and en_route_at is not null and client_notified_at is null;
  if found then perform private.notify_client(p_visit, 'en_camino'); end if;
end $$;

-- Encuesta desde el link público: una vez, con la visita terminada y el link vigente.
create or replace function public.public_rate(p_token text, p_rating int, p_comment text default null) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  update public.visit v set rating = p_rating, rating_comment = nullif(left(trim(p_comment), 500), ''), rated_at = now()
    from public.share_link s where s.token = p_token and s.visit_id = v.id and s.revoked_at is null and s.expires_at > now()
     and v.status = 'done' and v.rating is null and p_rating between 1 and 5;
  return found;
end $$;

-- La página pública sabe si ya calificó. Con encuesta, el link dura 48 h después de terminar en lugar de 2.
create or replace function public.public_visit_survey(p_token text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ask', v.status = 'done' and v.rating is null and coalesce((co.settings->'avisos_cliente'->>'encuesta')::boolean, false), 'rating', v.rating)
    from public.share_link s join public.visit v on v.id = s.visit_id join public.company co on co.id = v.company_id
   where s.token = p_token and s.revoked_at is null and s.expires_at > now()
$$;
create or replace function private.share_link_on_visit_done() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('done', 'missed', 'cancelled') and old.status is distinct from new.status then
    update public.share_link set expires_at = least(expires_at, now() + case when new.status = 'done' and exists (select 1 from public.company
        where id = new.company_id and (settings->'avisos_cliente'->>'encuesta')::boolean) then interval '48 hours' else interval '2 hours' end)
     where visit_id = new.id and revoked_at is null;
  end if;
  return null;
end $$;

create or replace function public.avisos_cliente_set(p_activo boolean, p_encuesta boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if public.current_user_role() in ('admin', 'subadmin') is not true then raise exception 'forbidden' using errcode = '42501'; end if;
  update public.company set settings = jsonb_set(coalesce(settings, '{}'), '{avisos_cliente}', jsonb_build_object('activo', coalesce(p_activo, false), 'encuesta', coalesce(p_encuesta, false)))
   where id = public.current_company_id();
end $$;

revoke execute on function private.phone_e164(text), private.share_token(uuid), private.notify_client(uuid, text), private.visit_notify_client(),
  public.public_rate(text, int, text), public.public_visit_survey(text), public.avisos_cliente_set(boolean, boolean) from public, anon, authenticated;
grant execute on function public.public_rate(text, int, text), public.public_visit_survey(text) to anon, authenticated;
grant execute on function public.avisos_cliente_set(boolean, boolean) to authenticated;
