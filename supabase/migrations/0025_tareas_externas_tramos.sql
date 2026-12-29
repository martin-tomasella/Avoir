-- 0025 — Tareas creadas desde otro sistema (Theron, mesa de ayuda de Inteltech) y horas por tramos.
-- * task.external_ref: referencia del sistema que la creó (p. ej. "theron-it:42"); única por empresa.
-- * task_time_entry: cada tramo trabajado (iniciar/retomar abre, pausar/finalizar cierra).
--   La tarea sigue en 'in_progress' mientras está pausada (el enum no cambia); "pausada" = sin tramo abierto.
-- * Webhooks nuevos: task.assigned, task.started, task.paused, task.cancelled. task.completed lleva los tramos.
-- * api_task_upsert: alta/reasignación/cancelación por external_ref (la usa POST /v1/tasks).
-- Aditivo. Rollback: drop function api_task_upsert, private.task_payload, private.webhook_on_task_insert;
--   drop table task_time_entry; alter table task drop column external_ref;
--   restaurar app_task_set_status (0007), app_my_tasks (0015) y webhook_on_task (0017).

alter table public.task add column if not exists external_ref text;
create unique index if not exists task_external_ref_uq on public.task (company_id, external_ref) where external_ref is not null;

create table public.task_time_entry (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.company on delete cascade,
  task_id     uuid not null references public.task on delete cascade,
  asset_id    uuid references public.asset on delete set null,
  started_at  timestamptz not null,
  ended_at    timestamptz check (ended_at is null or ended_at >= started_at),
  created_at  timestamptz not null default now()
);
create index task_time_entry_task_idx on public.task_time_entry (task_id, started_at);
create unique index task_time_entry_open_uq on public.task_time_entry (task_id) where ended_at is null;
alter table public.task_time_entry enable row level security;
create policy task_time_entry_sel on public.task_time_entry for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
revoke all on public.task_time_entry from anon;
grant select on public.task_time_entry to authenticated;

alter table public.webhook_subscription drop constraint if exists webhook_subscription_events_check;
alter table public.webhook_subscription add constraint webhook_subscription_events_check check (
  events <@ array['alarm.created','alarm.closed','visit.completed','form.submitted','workday.started','workday.ended',
                  'task.completed','task.assigned','task.started','task.paused','task.cancelled']::text[]
  and cardinality(events) > 0);

-- Datos de la tarea para los webhooks, con sus tramos.
create or replace function private.task_payload(p_task uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'task_id', t.id, 'number', t.number, 'external_ref', t.external_ref, 'title', t.title, 'status', t.status,
    'asset_id', t.asset_id, 'asset_name', coalesce(a.person_name, a.alias), 'started_at', t.started_at, 'finished_at', t.finished_at, 'notes', t.notes,
    'paused', t.status = 'in_progress' and not exists (select 1 from public.task_time_entry e where e.task_id = t.id and e.ended_at is null),
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'asset_id', e.asset_id, 'started_at', e.started_at, 'ended_at', e.ended_at)
                           order by e.started_at) from public.task_time_entry e where e.task_id = t.id), '[]'))
  from public.task t left join public.asset a on a.id = t.asset_id where t.id = p_task
$$;

create or replace function private.webhook_on_task() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'done' and old.status is distinct from 'done' then
    perform private.emit_webhook(new.company_id, 'task.completed', private.task_payload(new.id));
  elsif new.status = 'cancelled' and old.status is distinct from 'cancelled' then
    perform private.emit_webhook(new.company_id, 'task.cancelled', private.task_payload(new.id));
  elsif new.asset_id is not null and new.asset_id is distinct from old.asset_id then
    perform private.emit_webhook(new.company_id, 'task.assigned', private.task_payload(new.id));
  end if;
  return null;
end $$;
drop trigger if exists task_webhook on public.task;
create trigger task_webhook after update of status, asset_id on public.task
  for each row execute function private.webhook_on_task();

create or replace function private.webhook_on_task_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.asset_id is not null then
    perform private.emit_webhook(new.company_id, 'task.assigned', private.task_payload(new.id));
  end if;
  return null;
end $$;
create trigger task_webhook_insert after insert on public.task
  for each row execute function private.webhook_on_task_insert();

-- App: iniciar/retomar abre un tramo, pausar y finalizar lo cierran.
create or replace function public.app_task_set_status(p_task uuid, p_status text, p_ts timestamptz default now(), p_notes text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); t public.task; abierto boolean;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_status not in ('in_progress','paused','done') then raise exception 'bad_status' using errcode = '22023'; end if;
  select * into t from public.task where id = p_task and asset_id = a for update;
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;
  if t.status in ('done','cancelled') then return jsonb_build_object('id', t.id, 'status', t.status); end if;
  abierto := exists (select 1 from public.task_time_entry where task_id = t.id and ended_at is null);

  if p_status = 'in_progress' then
    if not abierto then
      insert into public.task_time_entry (company_id, task_id, asset_id, started_at) values (t.company_id, t.id, a, p_ts);
    end if;
    update public.task set status = 'in_progress', started_at = coalesce(started_at, p_ts) where id = t.id;
    if not abierto then perform private.emit_webhook(t.company_id, 'task.started', private.task_payload(t.id)); end if;
    return jsonb_build_object('id', t.id, 'status', 'in_progress');
  end if;

  update public.task_time_entry set ended_at = greatest(p_ts, started_at) where task_id = t.id and ended_at is null;
  if p_status = 'paused' then
    if abierto then perform private.emit_webhook(t.company_id, 'task.paused', private.task_payload(t.id)); end if;
    return jsonb_build_object('id', t.id, 'status', 'paused');
  end if;
  update public.task set status = 'done', started_at = coalesce(started_at, p_ts), finished_at = p_ts,
                         notes = coalesce(left(p_notes, 2000), notes) where id = t.id;
  return jsonb_build_object('id', t.id, 'status', 'done');
end $$;
revoke execute on function public.app_task_set_status(uuid, text, timestamptz, text) from public, anon;
grant execute on function public.app_task_set_status(uuid, text, timestamptz, text) to authenticated;

-- La app ve 'paused' cuando la tarea está en curso, ya tuvo tramos y ninguno está abierto.
create or replace function public.app_my_tasks() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', t.id, 'number', t.number, 'title', t.title, 'description', t.description,
             'type', coalesce(tt.name, t.type), 'priority', t.priority,
             'type_color', tt.color, 'type_icon', tt.icon,
             'status', case when t.status = 'in_progress'
                             and exists (select 1 from public.task_time_entry e where e.task_id = t.id)
                             and not exists (select 1 from public.task_time_entry e where e.task_id = t.id and e.ended_at is null)
                            then 'paused' else t.status::text end,
             'scheduled_at', t.scheduled_at,
             'form_template_id', coalesce(t.form_template_id, tt.form_template_id),
             'place', case when cp.id is not null then jsonb_build_object(
                 'name', cp.name, 'radius_m', cp.radius_m,
                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end)
             order by case t.priority when 'critical' then 0 when 'high' then 1 when 'normal' then 2 else 3 end,
                      t.scheduled_at nulls last, t.created_at)
      from public.task t
      left join public.task_type tt on tt.id = t.type_id
      left join public.control_point cp on cp.id = t.control_point_id
     where t.asset_id = a and t.status in ('pending','assigned','in_progress')), '[]'::jsonb);
end $$;

-- API: alta o cambio de una tarea por external_ref.
-- p: {external_ref, title, description, priority, asset_id, client_id, scheduled_at, cancel}.
create or replace function public.api_task_upsert(p_company uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare ref text := nullif(trim(p->>'external_ref'), ''); v_asset uuid := nullif(p->>'asset_id', '')::uuid;
        v_cp uuid; v_prio text := coalesce(nullif(p->>'priority', ''), 'normal'); t public.task;
        cancelar boolean := coalesce((p->>'cancel')::boolean, false);
begin
  if ref is null or length(ref) > 80 then raise exception 'external_ref requerido (máx. 80)' using errcode = '22023'; end if;
  if v_prio not in ('low','normal','high','critical') then raise exception 'priority inválida' using errcode = '22023'; end if;
  if v_asset is not null and not exists (select 1 from public.asset where id = v_asset and company_id = p_company) then
    raise exception 'asset_id no es de la empresa' using errcode = '22023';
  end if;
  if nullif(p->>'client_id', '') is not null then
    select control_point_id into v_cp from public.client where id = (p->>'client_id')::uuid and company_id = p_company;
    if not found then raise exception 'client_id no es de la empresa' using errcode = '22023'; end if;
  end if;

  select * into t from public.task where company_id = p_company and external_ref = ref for update;
  if not found then
    if cancelar then raise exception 'no existe' using errcode = '22023'; end if;
    insert into public.task (company_id, external_ref, title, description, priority, asset_id, control_point_id, scheduled_at, status)
    values (p_company, ref, left(coalesce(p->>'title', ref), 200), left(p->>'description', 4000), v_prio, v_asset, v_cp,
            nullif(p->>'scheduled_at', '')::timestamptz,
            (case when v_asset is null then 'pending' else 'assigned' end)::public.task_status)
    returning * into t;
  elsif cancelar then
    update public.task_time_entry set ended_at = now() where task_id = t.id and ended_at is null;
    update public.task set status = 'cancelled' where id = t.id and status not in ('done','cancelled');
  else
    -- Reasignación con un tramo abierto: se cierra el del técnico anterior.
    if v_asset is not null then
      update public.task_time_entry set ended_at = now() where task_id = t.id and ended_at is null and asset_id is distinct from v_asset;
    end if;
    update public.task set
      title = coalesce(left(p->>'title', 200), title), description = coalesce(left(p->>'description', 4000), description),
      priority = v_prio, control_point_id = coalesce(v_cp, control_point_id),
      scheduled_at = coalesce(nullif(p->>'scheduled_at', '')::timestamptz, scheduled_at),
      asset_id = coalesce(v_asset, asset_id),
      status = case when status = 'pending' and coalesce(v_asset, asset_id) is not null then 'assigned' else status end
    where id = t.id;
  end if;
  return private.task_payload(t.id);
end $$;
revoke execute on function public.api_task_upsert(uuid, jsonb) from public, anon, authenticated;
revoke execute on function private.task_payload(uuid) from public, anon, authenticated;
grant execute on function public.api_task_upsert(uuid, jsonb) to service_role;
