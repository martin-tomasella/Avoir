-- 0039 — AV-07: reportes en PDF y XLSX, reporte de km, envío por la central de avisos y "Enviar ahora" que no toca el horario.
alter table public.report_schedule drop constraint report_schedule_kind_check;
alter table public.report_schedule add constraint report_schedule_kind_check check (kind in ('visits', 'tasks', 'alarms', 'forms', 'patrols', 'workday', 'km'));
alter table public.report_schedule add column run_requested_at timestamptz;
alter table public.report_run add column file_pdf text, add column file_xlsx text;

create or replace function public.report_km(p_company uuid, p_from timestamptz, p_to timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('Persona', r.activo, 'Km', r.km, 'Vel. máx. (km/h)', round(r.vel_max::numeric),
           'Vel. promedio en movimiento', r.vel_prom_en_mov, 'Posiciones', r.posiciones,
           'Último reporte', to_char(r.ultimo_reporte at time zone (select timezone from public.company where id = p_company), 'DD/MM/YYYY HH24:MI')) order by r.km desc), '[]')
    from private.resumen_activos(p_company, p_from, p_to) r
$$;

-- Vencidas por horario + las pedidas a mano (que no cambian la programación: antes "Enviar ahora" le corría la hora).
create or replace function public.report_due() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'name', s.name, 'kind', s.kind, 'company', c.name,
           'manual', m.manual, 'period_to', case when m.manual then now() else x.slot end,
           'period_from', case when m.manual then now() else x.slot end - case s.frequency when 'daily' then interval '1 day' when 'weekly' then interval '7 days' else interval '1 month' end)), '[]')
    from public.report_schedule s
    join public.company c on c.id = s.company_id
    cross join lateral (select coalesce(c.timezone, 'America/Argentina/Buenos_Aires') tz) z
    cross join lateral (select ((now() at time zone z.tz)::date + make_time(s.hour, 0, 0)) at time zone z.tz slot) x
    cross join lateral (select s.run_requested_at is not null manual) m
   where m.manual or (s.active and now() >= x.slot and (s.last_run_at is null or s.last_run_at < x.slot)
     and (s.frequency = 'daily'
          or (s.frequency = 'weekly' and extract(isodow from now() at time zone z.tz) = s.weekday)
          or (s.frequency = 'monthly' and extract(day from now() at time zone z.tz) = s.monthday)))
$$;

create or replace function public.report_run_now(p_schedule uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.report_schedule set run_requested_at = now() where id = p_schedule and company_id = public.current_company_id()
     and public.current_user_role() in ('admin', 'subadmin');
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;
  perform private.call_function('report-run');
end $$;

-- Archivo listo: avisa a los destinatarios (emails o teléfonos) con un link corto que vence en 7 días.
create or replace function public.report_deliver(p_run uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare r public.report_run; s public.report_schedule; tz text; base text; n int; dest jsonb;
begin
  select * into r from public.report_run where id = p_run;
  select * into s from public.report_schedule where id = r.schedule_id;
  if s.id is null then return 0; end if;
  select timezone into tz from public.company where id = r.company_id;
  base := 'https://ohmovnyeypeppswqxzhx.supabase.co/functions/v1/report-file?id=' || r.id;
  select jsonb_agg(case when x like '+%' then jsonb_build_object('nombre', x, 'telefono', x) else jsonb_build_object('nombre', x, 'email', x) end) into dest from unnest(s.recipients) x;
  n := private.notify(r.company_id, 'reporte', 2, s.name,
    format('Del %s al %s, %s filas. PDF: %s Excel: %s (vence en 7 días)', to_char(r.period_from at time zone tz, 'DD/MM'), to_char(r.period_to at time zone tz, 'DD/MM'),
           coalesce(r.rows, 0), base || '&f=pdf', base || '&f=xlsx'),
    'reporte:' || r.id, base || '&f=pdf', now(), dest);
  update public.report_run set status = 'sent' where id = r.id;
  return n;
end $$;

-- Para report-file: la ruta del archivo, solo si el link sigue vigente.
create or replace function public.report_file(p_run uuid, p_format text) returns text
language sql stable security definer set search_path = '' as $$
  select case p_format when 'pdf' then file_pdf when 'xlsx' then file_xlsx end from public.report_run where id = p_run and created_at > now() - interval '7 days'
$$;

revoke execute on function public.report_km(uuid, timestamptz, timestamptz), public.report_due(), public.report_deliver(uuid), public.report_file(uuid, text),
  public.report_run_now(uuid) from public, anon, authenticated;
grant execute on function public.report_km(uuid, timestamptz, timestamptz), public.report_due(), public.report_deliver(uuid), public.report_file(uuid, text) to service_role;
grant execute on function public.report_run_now(uuid) to authenticated;
