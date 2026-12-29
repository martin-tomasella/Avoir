-- 0054 — Histórico de 12 meses por dispositivo (decisión de Martín, 29/12/2026).
-- Todas las noches se borran las posiciones y el registro de recepción de más de 12 meses. La última posición de cada
-- dispositivo no se borra nunca: es la "última ubicación conocida". Eventos, alarmas, jornadas y formularios no se tocan.
create function private.retencion() returns bigint
language plpgsql security definer set search_path = '' as $$
declare d uuid; corte timestamptz := now() - interval '12 months'; n bigint := 0; k bigint;
begin
  for d in select id from public.device loop   -- por equipo: usa el índice (device_id, ts)
    delete from public.position where device_id = d and ts < corte
       and ts < (select max(p.ts) from public.position p where p.device_id = d);
    get diagnostics k = row_count; n := n + k;
    delete from public.ingest_log where device_id = d and at < corte;
  end loop;
  return n;
end $$;
revoke execute on function private.retencion() from public, anon, authenticated;
select cron.schedule('retencion', '40 6 * * *', 'select private.retencion()');  -- 03:40 de Argentina

-- Con un año de datos los índices sin uso pesan: uno repite al único (device_id, ts) y el espacial nunca se consultó.
drop index public.position_device_id_ts_idx;
drop index public.position_geom_idx;
