-- Velocidad/rumbo derivados: Android (geolocator) entrega speed=0 y heading=0
-- cuando el fix no trae esos datos. Si llegan nulos o en 0, se calculan con el
-- fix anterior del mismo equipo (≤10 min antes). Es BEFORE INSERT, así que
-- position_rules (AFTER) evalúa el exceso de velocidad con el valor derivado.
create or replace function private.derive_motion() returns trigger
language plpgsql set search_path = '' as $$
declare
  prev record;
  dt double precision;
  dist double precision;
begin
  if coalesce(new.speed, 0) > 0 then
    return new;
  end if;
  select p.ts, p.geom into prev
  from public.position p
  where p.device_id = new.device_id and p.ts < new.ts and p.ts > new.ts - interval '10 minutes'
  order by p.ts desc limit 1;
  if prev.ts is null then
    return new;
  end if;
  dt := extract(epoch from new.ts - prev.ts);
  dist := public.st_distance(prev.geom, new.geom);
  new.speed := round((dist / dt * 3.6)::numeric, 1);
  if dist >= 10 and coalesce(new.heading, 0) = 0 then
    new.heading := round(degrees(public.st_azimuth(prev.geom, new.geom))::numeric);
  end if;
  new.attributes := coalesce(new.attributes, '{}'::jsonb) || '{"motion":"derived"}';
  return new;
end $$;

create trigger position_derive_motion before insert on public.position
for each row execute function private.derive_motion();
