-- El envío a Contaduría informa empresas reales, nunca las demo, y nadie de afuera lo puede disparar.
begin;
insert into public.company (name) values ('Prueba Contaduría SA'), ('Prueba Demo');
select private.enviar_contaduria();
do $$ declare b text := (select body::text from net.calls where url like '%/ingesta' order by id desc limit 1); begin
  assert b like '%Prueba Contaduría SA%', 'falta la empresa';
  assert b not like '%Prueba Demo%', 'manda empresas demo';
  assert not has_function_privilege('authenticated', 'private.enviar_contaduria()', 'execute'), 'ejecutable por usuarios';
end $$;
rollback;
