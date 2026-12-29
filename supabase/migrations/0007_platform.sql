-- 0007 — Plataforma: RLS por rol en el resto de las tablas, geozonas y velocidad → eventos/alarmas,
-- RPC de la app (tareas y formularios) y recorridos.

-- ── RLS por rol: leer = tenant; escribir = admin/subadmin (tareas también operator) ──
do $$
declare t text;
begin
  foreach t in array array['group','asset','geozone','control_point','work_schedule','form_template'] loop
    execute format('drop policy if exists %1$s_tenant on public.%1$I', t);
    execute format($f$create policy %1$s_sel on public.%1$I for select to authenticated
      using ((select public.is_super_admin()) or company_id = (select public.current_company_id()))$f$, t);
    execute format($f$create policy %1$s_write on public.%1$I for all to authenticated
      using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
             and (select public.current_user_role()) in ('admin','subadmin')))
      with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
             and (select public.current_user_role()) in ('admin','subadmin')))$f$, t);
  end loop;
end $$;

drop policy if exists task_tenant on public.task;
create policy task_sel on public.task for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy task_write on public.task for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin','operator')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin','operator')));

-- Envíos de formularios: solo lectura para usuarios; se crean por app_submit_form().
drop policy if exists form_submission_tenant on public.form_submission;
create policy form_submission_sel on public.form_submission for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
revoke insert, update, delete, truncate on public.form_submission from anon, authenticated;

drop policy if exists user_group_tenant on public.user_group;
create policy user_group_sel on public.user_group for select to authenticated
  using ((select public.is_super_admin()) or exists (select 1 from public.app_user u
         where u.id = user_group.user_id and u.company_id = (select public.current_company_id())));
create policy user_group_write on public.user_group for all to authenticated
  using ((select public.is_super_admin()) or ((select public.current_user_role()) = 'admin'
         and exists (select 1 from public.app_user u where u.id = user_group.user_id and u.company_id = (select public.current_company_id()))
         and exists (select 1 from public."group" g where g.id = user_group.group_id and g.company_id = (select public.current_company_id()))))
  with check ((select public.is_super_admin()) or ((select public.current_user_role()) = 'admin'
         and exists (select 1 from public.app_user u where u.id = user_group.user_id and u.company_id = (select public.current_company_id()))
         and exists (select 1 from public."group" g where g.id = user_group.group_id and g.company_id = (select public.current_company_id()))));

drop policy if exists asset_schedule_tenant on public.asset_schedule;
create policy asset_schedule_sel on public.asset_schedule for select to authenticated
  using ((select public.is_super_admin()) or exists (select 1 from public.asset a
         where a.id = asset_schedule.asset_id and a.company_id = (select public.current_company_id())));
create policy asset_schedule_write on public.asset_schedule for all to authenticated
  using ((select public.is_super_admin()) or ((select public.current_user_role()) in ('admin','subadmin')
         and exists (select 1 from public.asset a where a.id = asset_schedule.asset_id and a.company_id = (select public.current_company_id()))
         and exists (select 1 from public.work_schedule w where w.id = asset_schedule.schedule_id and w.company_id = (select public.current_company_id()))))
  with check ((select public.is_super_admin()) or ((select public.current_user_role()) in ('admin','subadmin')
         and exists (select 1 from public.asset a where a.id = asset_schedule.asset_id and a.company_id = (select public.current_company_id()))
         and exists (select 1 from public.work_schedule w where w.id = asset_schedule.schedule_id and w.company_id = (select public.current_company_id()))));

-- ── Columnas para tareas y formularios ─────────────────────────────────────
alter table public.task
  add column if not exists form_template_id uuid references public.form_template(id) on delete set null,
  add column if not exists started_at timestamptz,
  add column if not exists finished_at timestamptz,
  add column if not exists notes text;
alter table public.form_submission
  add column if not exists task_id uuid references public.task(id) on delete set null,
  add column if not exists client_id uuid;
create unique index if not exists form_submission_client_uq on public.form_submission(client_id);

-- ── Geozonas y velocidad: evaluación por posición recibida ───────────────────
-- geozone.rules: {"alarm": "enter"|"exit"|"both"}  ·  company.settings: {"max_speed": km/h}
create table if not exists private.asset_zone_state (
  asset_id   uuid not null,
  geozone_id uuid not null,
  inside     boolean not null,
  since      timestamptz not null,
  primary key (asset_id, geozone_id)
);

create or replace function private.raise_alarm(p_company uuid, p_asset uuid, p_device uuid, p_type text, p_desc text, p_ts timestamptz)
  returns void language sql security definer set search_path = '' as $$
  insert into public.alarm(company_id, asset_id, device_id, type, status, description, event_ts, last_event_ts)
  values (p_company, p_asset, p_device, p_type, 'active', p_desc, p_ts, p_ts)
  on conflict ((coalesce(asset_id, device_id)), type) where status <> 'closed'
  do update set hits = public.alarm.hits + 1, description = excluded.description,
                last_event_ts = greatest(public.alarm.last_event_ts, excluded.last_event_ts)
$$;
revoke execute on function private.raise_alarm(uuid, uuid, uuid, text, text, timestamptz) from public, anon, authenticated;

create or replace function private.on_position() returns trigger
  language plpgsql security definer set search_path = '' as $$
declare
  z record; v_was boolean; v_since timestamptz; v_max float8;
  v_fresh boolean := new.ts > now() - interval '10 minutes';  -- buffers viejos: registran, no alarman
begin
  if new.asset_id is null then
    return null;
  end if;

  select case when c.settings->>'max_speed' ~ '^[0-9]+(\.[0-9]+)?$' then (c.settings->>'max_speed')::float8 end
    into v_max from public.company c where c.id = new.company_id;
  if v_fresh and v_max is not null and new.speed > v_max then
    perform private.raise_alarm(new.company_id, new.asset_id, new.device_id, 'overspeed',
      format('Exceso de velocidad: %s km/h (máx %s)', round(new.speed::numeric), v_max), new.ts);
  end if;

  for z in
    select g.id, g.name, g.rules, public.st_covers(g.geom, new.geom) as inside
      from public.geozone g where g.company_id = new.company_id and g.active
  loop
    select s.inside, s.since into v_was, v_since
      from private.asset_zone_state s where s.asset_id = new.asset_id and s.geozone_id = z.id;
    if not found then
      insert into private.asset_zone_state values (new.asset_id, z.id, z.inside, new.ts);
      continue;  -- primer dato de esta zona: fija estado, sin evento
    end if;
    -- ponytail: posiciones fuera de orden se ignoran para zonas; alcanza para el piloto.
    continue when new.ts <= v_since or v_was = z.inside;

    update private.asset_zone_state set inside = z.inside, since = new.ts
     where asset_id = new.asset_id and geozone_id = z.id;
    insert into public.event(company_id, device_id, asset_id, type, ts, geom, payload)
    values (new.company_id, new.device_id, new.asset_id,
            case when z.inside then 'geozone_enter' else 'geozone_exit' end, new.ts, new.geom,
            jsonb_build_object('geozone_id', z.id, 'geozone', z.name))
    on conflict (device_id, type, ts) do nothing;
    if v_fresh and (z.rules->>'alarm') in ('both', case when z.inside then 'enter' else 'exit' end) then
      perform private.raise_alarm(new.company_id, new.asset_id, new.device_id, 'geozone',
        format('%s la geozona "%s"', case when z.inside then 'Entró a' else 'Salió de' end, z.name), new.ts);
    end if;
  end loop;
  return null;
end $$;
drop trigger if exists position_rules on public.position;
create trigger position_rules after insert on public.position
  for each row execute function private.on_position();

-- ── RPC de la app (llegan vía colector con el JWT del usuario) ───────────────
create or replace function private.my_app_asset() returns uuid
  language sql stable security definer set search_path = '' as $$
  select d.asset_id from public.device d
    join public.app_user u on u.id = d.user_id and u.active
    join public.company c on c.id = d.company_id and c.active
   where d.user_id = auth.uid() and d.kind = 'app' and d.active
   limit 1
$$;
revoke execute on function private.my_app_asset() from public, anon, authenticated;

create or replace function public.app_my_tasks() returns jsonb
  language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', t.id, 'title', t.title, 'description', t.description, 'type', t.type,
             'status', t.status, 'scheduled_at', t.scheduled_at, 'form_template_id', t.form_template_id,
             'place', case when cp.id is not null then jsonb_build_object(
                 'name', cp.name, 'radius_m', cp.radius_m,
                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end)
             order by t.scheduled_at nulls last, t.created_at)
      from public.task t left join public.control_point cp on cp.id = t.control_point_id
     where t.asset_id = a and t.status in ('pending','assigned','in_progress')), '[]'::jsonb);
end $$;
revoke execute on function public.app_my_tasks() from public, anon;
grant execute on function public.app_my_tasks() to authenticated;

create or replace function public.app_task_set_status(p_task uuid, p_status text, p_ts timestamptz default now(), p_notes text default null)
  returns jsonb language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); t public.task;
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_status not in ('in_progress','done') then
    raise exception 'bad_status' using errcode = '22023';
  end if;
  select * into t from public.task where id = p_task and asset_id = a for update;
  if not found then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if t.status in ('done','cancelled') or t.status::text = p_status then
    return jsonb_build_object('id', t.id, 'status', t.status);  -- idempotente
  end if;
  update public.task set
    status = p_status::public.task_status,
    started_at = coalesce(started_at, p_ts),
    finished_at = case when p_status = 'done' then p_ts else finished_at end,
    notes = coalesce(left(p_notes, 2000), notes)
  where id = t.id;
  return jsonb_build_object('id', t.id, 'status', p_status);
end $$;
revoke execute on function public.app_task_set_status(uuid, text, timestamptz, text) from public, anon;
grant execute on function public.app_task_set_status(uuid, text, timestamptz, text) to authenticated;

create or replace function public.app_forms() returns jsonb
  language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'schema', f.schema) order by f.name)
      from public.form_template f
     where f.published and f.company_id = (select company_id from public.asset where id = a)), '[]'::jsonb);
end $$;
revoke execute on function public.app_forms() from public, anon;
grant execute on function public.app_forms() to authenticated;

create or replace function public.app_submit_form(p_client_id uuid, p_template uuid, p_data jsonb, p_ts timestamptz,
                                                  p_lat float8 default null, p_lon float8 default null, p_task uuid default null)
  returns jsonb language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); v_company uuid; v_id uuid;
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_client_id is null or jsonb_typeof(p_data) <> 'object' or octet_length(p_data::text) > 65536 then
    raise exception 'bad_form' using errcode = '22023';
  end if;
  select company_id into v_company from public.asset where id = a;
  if not exists (select 1 from public.form_template where id = p_template and company_id = v_company and published) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_task is not null and not exists (select 1 from public.task where id = p_task and asset_id = a) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  insert into public.form_submission(company_id, template_id, asset_id, user_id, data, geom, ts, task_id, client_id)
  values (v_company, p_template, a, auth.uid(), p_data,
          case when p_lat between -90 and 90 and p_lon between -180 and 180
               then public.st_setsrid(public.st_makepoint(p_lon, p_lat), 4326)::public.geography end,
          least(coalesce(p_ts, now()), now() + interval '5 minutes'), p_task, p_client_id)
  on conflict (client_id) do nothing
  returning id into v_id;
  if v_id is null then
    select id into v_id from public.form_submission where client_id = p_client_id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;
revoke execute on function public.app_submit_form(uuid, uuid, jsonb, timestamptz, float8, float8, uuid) from public, anon;
grant execute on function public.app_submit_form(uuid, uuid, jsonb, timestamptz, float8, float8, uuid) to authenticated;

-- ── Recorridos (web): respeta RLS del usuario ────────────────────────────────
create or replace function public.asset_track(p_asset uuid, p_from timestamptz, p_to timestamptz)
  returns table(ts timestamptz, lat float8, lon float8, speed real)
  language sql stable security invoker set search_path = '' as $$
  select p.ts, public.st_y(p.geom::public.geometry), public.st_x(p.geom::public.geometry), p.speed
    from public.position p
   where p.asset_id = p_asset and p.ts >= p_from and p.ts <= least(p_to, p_from + interval '7 days')
   order by p.ts
   limit 20000
$$;
revoke execute on function public.asset_track(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.asset_track(uuid, timestamptz, timestamptz) to authenticated;

-- ── Realtime de tareas (web) ────────────────────────────────────────────────
do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'task') then
    alter publication supabase_realtime add table public.task;
  end if;
end $$;
