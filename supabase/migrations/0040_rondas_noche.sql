-- 0040 — AV-04 Rondas: horarios que cruzan la medianoche, novedades por punto y cumplimiento por persona y período.
create or replace function private.patrol_sweep() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0; loc timestamp; last timestamptz; win timestamptz;
begin
  for r in select pr.id from public.patrol_run pr join public.patrol p on p.id = pr.patrol_id
            where pr.status = 'in_progress' and pr.started_at < now() - make_interval(mins => p.frequency_min + p.tolerance_min) loop
    perform private.patrol_close(r.id);
    n := n + 1;
  end loop;

  for r in select p.*, coalesce(c.timezone, 'America/Argentina/Buenos_Aires') tzn from public.patrol p
             join public.company c on c.id = p.company_id where p.active loop
    loc := now() at time zone r.tzn;
    -- A las 03:00 de una ronda de 22:00 a 06:00 corre el turno que empezó ayer.
    continue when not (private.in_window(loc::time, r.start_time, r.end_time)
                       and extract(isodow from private.lone_worker_shift_day(loc, r.start_time, r.end_time))::int = any (r.days));
    win := (private.lone_worker_shift_day(loc, r.start_time, r.end_time) + r.start_time) at time zone r.tzn;
    select max(started_at) into last from public.patrol_run where patrol_id = r.id;
    continue when greatest(coalesce(last, '-infinity'), win) + make_interval(mins => r.frequency_min + r.tolerance_min) > now();
    continue when exists (select 1 from public.alarm al where al.company_id = r.company_id and al.type = 'patrol_not_started'
                            and al.status <> 'closed' and al.description like '%"' || r.name || '"%');
    perform private.raise_alarm(r.company_id, r.asset_id, null, 'patrol_not_started',
      format('Ronda "%s" no iniciada (última: %s)', r.name, coalesce(to_char(last at time zone r.tzn, 'DD/MM HH24:MI'), 'nunca')), now());
    n := n + 1;
  end loop;
  return n;
end $$;

-- Novedad sobre un punto ya marcado, mientras la ronda está en curso o recién terminada.
create or replace function public.app_patrol_note(p_run uuid, p_point uuid, p_note text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  update public.patrol_check pc set note = nullif(left(trim(p_note), 1000), '') from public.patrol_run r
   where pc.run_id = p_run and pc.control_point_id = p_point and r.id = p_run and r.asset_id = a
     and (r.status = 'in_progress' or r.finished_at > now() - interval '30 minutes');
  return jsonb_build_object('ok', found);
end $$;

-- Cumplimiento por ronda y persona, más puntos salteados y novedades del período.
create or replace function public.patrol_report(p_from timestamptz, p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c uuid := private.my_company_ops();
begin
  return jsonb_build_object(
    'resumen', (select coalesce(jsonb_agg(x order by x->>'ronda', x->>'persona'), '[]') from (
        select jsonb_build_object('ronda', p.name, 'persona', coalesce(a.person_name, a.alias, 'Sin persona'), 'corridas', count(*),
                 'completas', count(*) filter (where r.status = 'completed'), 'marcados', sum(k.n), 'esperados', sum(cardinality(p.points))) x
          from public.patrol_run r join public.patrol p on p.id = r.patrol_id left join public.asset a on a.id = r.asset_id
          cross join lateral (select count(*) n from public.patrol_check pc where pc.run_id = r.id) k
         where r.company_id = c and r.started_at >= p_from and r.started_at < p_to and r.status <> 'in_progress'
         group by p.name, coalesce(a.person_name, a.alias, 'Sin persona')) s),
    'salteados', (select coalesce(jsonb_agg(x order by x->>'punto'), '[]') from (
        select jsonb_build_object('punto', cp.name, 'veces', count(*)) x
          from public.patrol_run r join public.patrol p on p.id = r.patrol_id cross join lateral unnest(p.points) pt
          join public.control_point cp on cp.id = pt
         where r.company_id = c and r.started_at >= p_from and r.started_at < p_to and r.status = 'incomplete'
           and not exists (select 1 from public.patrol_check pc where pc.run_id = r.id and pc.control_point_id = pt)
         group by cp.name) s),
    'novedades', (select coalesce(jsonb_agg(x), '[]') from (
        select jsonb_build_object('ts', pc.ts, 'punto', cp.name, 'persona', coalesce(a.person_name, a.alias), 'nota', pc.note) x
          from public.patrol_check pc join public.patrol_run r on r.id = pc.run_id join public.control_point cp on cp.id = pc.control_point_id
          left join public.asset a on a.id = r.asset_id
         where pc.company_id = c and pc.note is not null and pc.ts >= p_from and pc.ts < p_to order by pc.ts desc limit 200) s));
end $$;
revoke execute on function public.app_patrol_note(uuid, uuid, text), public.patrol_report(timestamptz, timestamptz) from public, anon;
grant execute on function public.app_patrol_note(uuid, uuid, text), public.patrol_report(timestamptz, timestamptz) to authenticated;
