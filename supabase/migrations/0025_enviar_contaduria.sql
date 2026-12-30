-- 0025 — Informa una vez por día a la Contaduría de Inteltech: empresas y licencias en uso (sin posiciones ni personas).
-- La clave se genera acá y queda en el vault; la Contaduría solo conoce su sha256.
select vault.create_secret(encode(extensions.gen_random_bytes(24), 'hex'), 'contaduria_clave', 'Clave de envío a la Contaduría de Inteltech');
create function private.enviar_contaduria() returns bigint language plpgsql security definer set search_path = '' as $$
declare ev jsonb;
begin
  select coalesce(jsonb_agg(e), '[]') into ev from (
    select jsonb_build_object('tipo', 'cliente', 'cliente', jsonb_build_object('ref', id, 'nombre', name, 'pais', case when country ~ '^[A-Z]{2}$' then country else 'AR' end)) e from public.company where active and name !~* 'demo'
    union all select jsonb_build_object('tipo', 'metrica', 'clave', 'empresas', 'valor', (select count(*) from public.company where active and name !~* 'demo'))
    union all select jsonb_build_object('tipo', 'metrica', 'clave', 'celulares_activos', 'valor', (select count(*) from public.device where active and kind = 'app'))
    union all select jsonb_build_object('tipo', 'metrica', 'clave', 'equipos_gps_activos', 'valor', (select count(*) from public.device where active and kind <> 'app'))
  ) t;
  return net.http_post('https://onrcafsqiwmrynkzqjla.supabase.co/functions/v1/ingesta', jsonb_build_object('eventos', ev), '{}'::jsonb,
    jsonb_build_object('Content-Type', 'application/json', 'x-api-key', (select decrypted_secret from vault.decrypted_secrets where name = 'contaduria_clave')), 20000);
end $$;
revoke execute on function private.enviar_contaduria() from public, anon, authenticated;
select cron.schedule('contaduria', '20 11 * * *', 'select private.enviar_contaduria()');
