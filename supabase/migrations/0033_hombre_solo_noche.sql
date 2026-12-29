-- 0033 — AV-01 Hombre solo: horarios que cruzan la medianoche, avisos del teléfono que llegan tarde y cierre con comentario.

-- Día y hora local a los que pertenece este momento: en un turno 20:00–06:00, las 03:00 del martes son del turno del lunes.
create or replace function private.lone_worker_shift_day(p_local timestamp, p_start time, p_end time) returns date
language sql immutable set search_path = '' as $$
  select p_local::date - case when p_start > p_end and date_trunc('minute', p_local)::time <= p_end then 1 else 0 end
$$;

create or replace function private.lone_worker_policy_for(p_asset uuid, p_at timestamptz default now())
returns public.lone_worker_policy
language sql stable security definer set search_path = '' as $$
  select p.* from public.asset a
    join public.company c on c.id = a.company_id
    cross join lateral (select p_at at time zone coalesce(c.timezone, 'America/Argentina/Buenos_Aires') t) l
    join public.lone_worker_policy p on p.company_id = a.company_id and p.active
         and (p.asset_id = a.id or p.group_id = a.group_id or (p.asset_id is null and p.group_id is null))
   where a.id = p_asset and a.active
     and private.in_window(l.t::time, p.start_time, p.end_time)
     and extract(isodow from private.lone_worker_shift_day(l.t, p.start_time, p.end_time))::int = any (p.days)
   order by (p.asset_id is not null) desc, (p.group_id is not null) desc, p.created_at
   limit 1
$$;

-- Próximo vencimiento: último check-in de este turno (o su inicio) + intervalo.
create or replace function private.lone_worker_due(p_asset uuid, p_pol public.lone_worker_policy, p_at timestamptz default now())
returns timestamptz language sql stable security definer set search_path = '' as $$
  select greatest((private.lone_worker_shift_day(p_at at time zone z.tz, p_pol.start_time, p_pol.end_time) + p_pol.start_time) at time zone z.tz,
                  coalesce((select last_checkin_at from public.lone_worker_state where asset_id = p_asset), '-infinity'))
         + make_interval(mins => p_pol.interval_min)
    from (select coalesce(timezone, 'America/Argentina/Buenos_Aires') tz from public.company where id = p_pol.company_id) z
$$;
drop function private.lone_worker_window_start(uuid, time, timestamptz);

-- p_ts: cuándo pasó. Sin señal, el teléfono guarda el aviso y lo reintenta; repetirlo no duplica. Devuelve algo para que
-- la app sepa que llegó (antes no devolvía nada y un corte era indistinguible de un éxito).
drop function public.app_lone_worker_alarm(text, double precision, double precision, text);
create function public.app_lone_worker_alarm(p_kind text, p_lat double precision default null, p_lon double precision default null,
  p_detail text default null, p_ts timestamptz default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; d uuid; g public.geography; tz text;
  t timestamptz := least(greatest(coalesce(p_ts, now()), now() - interval '7 days'), now());
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_kind not in ('fall_detected', 'silent_panic', 'lone_worker_timeout') then raise exception 'tipo inválido' using errcode = '22023'; end if;
  select s.company_id, coalesce(k.timezone, 'America/Argentina/Buenos_Aires') into c, tz
    from public.asset s join public.company k on k.id = s.company_id where s.id = a;
  select id into d from public.device where user_id = auth.uid() and kind = 'app' and active limit 1;
  g := case when p_lat is not null then public.st_setsrid(public.st_makepoint(p_lon, p_lat), 4326)::public.geography end;
  insert into public.event (company_id, device_id, asset_id, type, ts, geom, payload)
  values (c, d, a, p_kind, t, g, jsonb_build_object('detail', p_detail)) on conflict (device_id, type, ts) do nothing;
  if found then
    perform private.raise_alarm(c, a, d, p_kind,
      case p_kind when 'fall_detected' then 'Posible caída sin respuesta' when 'silent_panic' then 'Pánico silencioso'
                  else 'Hombre solo: no respondió el control' end
      || coalesce(' · ' || p_detail, '')
      || case when t < now() - interval '2 minutes' then ' · recibida con demora, ocurrió ' || to_char(t at time zone tz, 'DD/MM HH24:MI') else '' end, t);
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke execute on function public.app_lone_worker_alarm(text, double precision, double precision, text, timestamptz) from public, anon;
grant execute on function public.app_lone_worker_alarm(text, double precision, double precision, text, timestamptz) to authenticated;
revoke execute on function private.lone_worker_shift_day(timestamp, time, time) from public, anon, authenticated;

-- Reconocer y cerrar con comentario, para cualquier alarma.
alter table public.alarm add column resolution text check (length(resolution) <= 1000);
grant update (resolution) on public.alarm to authenticated;

-- El vigía pasa a cada 30 s: 5 min de gracia + 30 s como máximo.
select cron.schedule('lone-worker-sweep', '30 seconds', 'select private.lone_worker_sweep()');
