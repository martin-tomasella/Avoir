-- 0044 — Auditoría: quién cambió qué en usuarios, empresa, equipos, claves, webhooks, horarios, geozonas y contactos.
-- No guarda secretos. Solo la leen los administradores y nadie la puede editar desde la API.
create table public.audit_log (
  id bigint generated always as identity primary key,
  company_id uuid references public.company on delete cascade,
  at timestamptz not null default now(),
  user_id uuid,                       -- null = proceso interno
  tabla text not null, accion text not null, registro uuid, antes jsonb, despues jsonb
);
create index audit_log_company_idx on public.audit_log (company_id, id desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from anon, authenticated;
grant select on public.audit_log to authenticated;
create policy audit_log_sel on public.audit_log for select to authenticated using ((select private.is_company_admin(company_id)));

create function private.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare a jsonb; d jsonb; k text;
  -- Secretos y campos que cambian solos: ni se guardan ni disparan un registro.
  fuera text[] := array['key_hash','secret','window_start','window_count','last_used_at','last_report_at'];
begin
  if tg_table_name = 'device' then fuera := fuera || array['status','status_at']; end if;
  if tg_op <> 'INSERT' then a := to_jsonb(old) - fuera; end if;
  if tg_op <> 'DELETE' then d := to_jsonb(new) - fuera; end if;
  if tg_op = 'UPDATE' then
    if a = d then return null; end if;
    for k in select jsonb_object_keys(d) loop            -- solo lo que cambió
      if a->k = d->k and k not in ('id', 'company_id') then a := a - k; d := d - k; end if;
    end loop;
  end if;
  k := case tg_table_name when 'company' then 'id' else 'company_id' end;
  -- Al borrar una empresa se van sus registros: no hay dónde anotarlo.
  if tg_op = 'DELETE' and not exists (select 1 from public.company where id = (a->>k)::uuid) then return null; end if;
  insert into public.audit_log (company_id, user_id, tabla, accion, registro, antes, despues)
  values ((coalesce(d, a)->>k)::uuid, auth.uid(), tg_table_name, lower(tg_op), (coalesce(d, a)->>'id')::uuid, a, d);
  return null;
end $$;
revoke execute on function private.audit() from public, anon, authenticated;

do $$ declare t text; begin
  foreach t in array array['app_user','company','device','api_key','webhook_subscription','work_schedule','geozone','contactos_aviso'] loop
    execute format('create trigger auditoria after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;
