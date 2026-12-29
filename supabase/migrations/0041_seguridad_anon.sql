-- 0041 — Seguridad 29/12: funciones de usuarios con sesión que no tienen por qué estar abiertas a anon.
-- form_receipt, public_* y visit share por token quedan abiertas a propósito (comprobante y seguimiento públicos).
do $$
declare f text;
begin
  foreach f in array array[
    'public.company_branding_set(jsonb)',
    'public.route_candidates(uuid, date)',
    'public.route_plan_save(uuid, date, uuid[], timestamp with time zone[], numeric, integer, text, boolean)',
    'public.visit_share_create(uuid)'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
