-- 0034 — NC-04: ventana horaria y duración por visita, y las paradas de un día para el optimizador.
alter table public.visit add column window_from time, add column window_to time,
  add column service_min int not null default 20 check (service_min between 1 and 600),
  add constraint visit_window_chk check (window_from is null or window_to is null or window_from < window_to);

-- Visitas pendientes del día de esas personas y, si se pide, las que no tienen a nadie asignado.
create or replace function public.route_stops(p_day date, p_assets uuid[], p_unassigned boolean default false) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c uuid := private.my_company_ops();
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('visit_id', v.id, 'asset_id', v.asset_id, 'client', cl.name, 'scheduled_at', v.scheduled_at,
             'window_from', to_char(v.window_from, 'HH24:MI'), 'window_to', to_char(v.window_to, 'HH24:MI'), 'service_min', v.service_min,
             'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry))
             order by coalesce(v.route_order, 999), v.scheduled_at), '[]')
      from public.visit v join public.company co on co.id = v.company_id
      left join public.client cl on cl.id = v.client_id
      left join public.control_point cp on cp.id = cl.control_point_id
     where v.company_id = c and v.status in ('scheduled', 'in_progress')
       and (v.asset_id = any (p_assets) or (p_unassigned and v.asset_id is null))
       and (v.scheduled_at at time zone coalesce(co.timezone, 'America/Argentina/Buenos_Aires'))::date = p_day);
end $$;
revoke execute on function public.route_stops(date, uuid[], boolean) from public, anon;
grant execute on function public.route_stops(date, uuid[], boolean) to authenticated;
