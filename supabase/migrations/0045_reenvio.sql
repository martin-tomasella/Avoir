-- 0045 — Después de restaurar un backup, los teléfonos reenvían lo de las últimas 72 h (la app lo conserva desde el 29/12/2026).
-- Se pide con: insert into private.reenvio (marca) values ('restauracion-AAAA-MM-DD'); lo hace restaurar.sh. Lo repetido se descarta solo.
create table private.reenvio (marca text primary key check (length(marca) between 1 and 60), created_at timestamptz not null default now());

create or replace function public.ingest_app(p_install text, p_msgs jsonb) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare v uuid; r jsonb; m text;
begin
  select d.id into v
    from public.device d
    join public.app_user u on u.id = d.user_id and u.active
    join public.company c on c.id = d.company_id and c.active
   where d.user_id = auth.uid() and d.kind = 'app' and d.identifier = p_install and d.active;
  if v is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  r := private.ingest(v, p_msgs);
  perform private.log_ingest(v, 'app', r);
  select marca into m from private.reenvio where created_at > now() - interval '7 days' order by created_at desc limit 1;
  return case when m is null then r else r || jsonb_build_object('resend', m) end;
end $$;
