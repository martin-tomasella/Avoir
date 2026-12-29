-- 0031 — NC-02 / AV-08: avisar cuando un webhook se pausa y no enviar nada de una suscripción pausada.

-- El hash de la clave no hace falta en la web: se lee solo lo que muestra la pantalla.
revoke all on public.api_key from anon, authenticated;
grant select (id, company_id, name, prefix, created_by, created_at, last_used_at, revoked_at) on public.api_key to authenticated;

create or replace function public.webhook_take_due(p_limit int default 50) returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    select d.id from public.webhook_delivery d join public.webhook_subscription s on s.id = d.subscription_id and s.active
     where d.status in ('pending', 'failed') and d.next_attempt_at <= now()
     order by d.next_attempt_at limit p_limit for update of d skip locked
  ), upd as (
    update public.webhook_delivery d set next_attempt_at = now() + interval '5 minutes'  -- reserva
      from due where d.id = due.id
    returning d.id, d.subscription_id, d.event, d.payload, d.attempt
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'event', u.event, 'payload', u.payload, 'attempt', u.attempt,
           'url', s.url, 'secret', s.secret)), '[]')
    from upd u join public.webhook_subscription s on s.id = u.subscription_id
$$;

create or replace function public.webhook_mark(p_id bigint, p_ok boolean, p_code int, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.webhook_delivery; delays interval[] := array['1 minute','5 minutes','30 minutes','2 hours']::interval[]; u text;
begin
  select * into d from public.webhook_delivery where id = p_id;
  if p_ok then
    update public.webhook_delivery set status = 'ok', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500), sent_at = now() where id = p_id;
  elsif d.attempt + 1 > cardinality(delays) then
    update public.webhook_delivery set status = 'dead', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500) where id = p_id;
    update public.webhook_subscription set active = false where id = d.subscription_id and active returning url into u;
    if u is not null then
      perform private.notify(d.company_id, 'alarma', 2, 'Webhook pausado',
        format('%s no respondió bien después de 5 intentos (última respuesta: %s). Reactivalo en Integraciones cuando esté arreglado.',
               u, coalesce(p_code::text, 'sin respuesta')),
        'webhook:' || d.subscription_id, 'https://avoir-seven.vercel.app/#/integraciones');
    end if;
  else
    update public.webhook_delivery set status = 'failed', attempt = d.attempt + 1, response_code = p_code,
      response_body = left(p_body, 500), next_attempt_at = now() + delays[d.attempt + 1] where id = p_id;
  end if;
end $$;

create or replace function public.webhook_retry(p_delivery bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.webhook_delivery d join public.webhook_subscription s on s.id = d.subscription_id
              where d.id = p_delivery and not s.active and private.is_company_admin(d.company_id)) then
    raise exception 'El webhook está pausado: activalo antes de reenviar.' using errcode = '55000';
  end if;
  update public.webhook_delivery set status = 'pending', next_attempt_at = now()
   where id = p_delivery and private.is_company_admin(company_id) is true;
  if not found then raise exception 'not found' using errcode = '42501'; end if;
end $$;
