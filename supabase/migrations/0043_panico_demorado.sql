-- 0043 — Un pánico que llega tarde (corte de red o del servidor) también genera alarma, marcado "recibido con demora".
-- Antes, con más de 10 minutos quedaba solo como evento y nadie se enteraba. La ingesta ya descarta lo de más de 7 días.
create or replace function private.on_panic() returns trigger
language plpgsql security definer set search_path to '' as $$
declare d text := 'Botón de pánico';
begin
  if new.ts < now() - interval '2 minutes' then
    d := d || ' · recibido con demora, ocurrió ' || to_char(new.ts at time zone coalesce(
      (select timezone from public.company where id = new.company_id), 'America/Argentina/Buenos_Aires'), 'DD/MM HH24:MI');
  end if;
  insert into public.alarm(company_id, asset_id, device_id, event_id, type, status, description, event_ts, last_event_ts)
  values (new.company_id, new.asset_id, new.device_id, new.id, 'panic', 'active', d, new.ts, new.ts)
  on conflict ((coalesce(asset_id, device_id)), type) where status <> 'closed'
  do update set hits = public.alarm.hits + 1,
                last_event_ts = greatest(public.alarm.last_event_ts, excluded.last_event_ts);
  return null;
end $$;
