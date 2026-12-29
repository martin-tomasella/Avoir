-- Perder datos y recuperarlos desde el teléfono: la marca llega, lo reenviado entra y lo repetido no se duplica.
begin;
\ir fixtures.sql
create function pg_temp.enviar() returns jsonb language sql as $$
  select public.ingest_app('install-a', (select jsonb_agg(jsonb_build_object('kind','position','ts', now() - g * interval '1 minute','lat',-34.6,'lon',-58.4)) from generate_series(1, 50) g)) $$;
grant execute on function pg_temp.enviar() to authenticated;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
do $$ declare r jsonb := pg_temp.enviar(); begin assert (r->>'pos')::int = 50 and not r ? 'resend', 'sin restauración no hay marca'; end $$;
reset role;
delete from position where ts > now() - interval '20 minutes';
insert into private.reenvio (marca) values ('restauracion-prueba');
set local role authenticated;
do $$ declare r jsonb := pg_temp.enviar(); begin assert r->>'resend' = 'restauracion-prueba' and (r->>'pos')::int = 19, 'recupera solo lo que faltaba: ' || r; end $$;
reset role;
do $$ begin assert (select count(*) from position) = 50, 'duplicó o perdió'; end $$;
rollback;
