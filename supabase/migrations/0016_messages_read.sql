-- 0016 — La app marca como leídos los mensajes de la oficina (la web muestra "leído").
create or replace function public.app_messages_read(p_upto bigint) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); n int;
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  update public.message set read_at = now()
   where asset_id = a and from_user is not null and read_at is null and id <= p_upto;
  get diagnostics n = row_count;
  return jsonb_build_object('read', n);
end $$;
revoke execute on function public.app_messages_read(bigint) from public, anon;
grant execute on function public.app_messages_read(bigint) to authenticated;
