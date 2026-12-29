begin;
\ir fixtures.sql
\ir visitas.sql
do $$ begin
  assert private.phone_e164('011 15-2233-4455') = '+5491122334455', private.phone_e164('011 15-2233-4455');
  assert private.phone_e164('11 2233-4455') = '+5491122334455' and private.phone_e164('+54 9 11 2233 4455') = '+5491122334455';
  assert private.phone_e164('0351 15 612-3456') = '+5493516123456' and private.phone_e164('3511234567') = '+5493511234567';
  assert private.phone_e164('+598 99 123 456') = '+59899123456';
  assert private.phone_e164('interno 23') is null and private.phone_e164(null) is null;
end $$;
-- Apagado: nadie recibe nada.
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
select app_visit_en_route('00000000-0000-0000-0000-000000000e01'); select eta_set('00000000-0000-0000-0000-000000000e01', 600);
do $$ begin assert (select count(*) from notification) = 0, 'escribió a un cliente sin permiso de la empresa'; end $$;
do $$ begin begin perform avisos_cliente_set(true, true); assert false, 'un agente lo activó'; exception when insufficient_privilege then null; end; end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1'); select avisos_cliente_set(true, true);

update visit set en_route_at = null, client_notified_at = null, eta = null;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
select app_visit_en_route('00000000-0000-0000-0000-000000000e01');
do $$ begin assert (select count(*) from notification) = 0, 'espera a tener la hora'; end $$;
select eta_set('00000000-0000-0000-0000-000000000e01', 600); select eta_set('00000000-0000-0000-0000-000000000e01', 500);
do $$ declare n notification; begin
  select * into strict n from notification;  -- uno solo, aunque la ETA se recalcule
  assert n.plantilla = 'visita_en_camino' and n.telefono = '+5491122334455' and n.titulo = 'Ana va en camino' and n.detalle like 'Llega cerca de las %#/s/%', n.detalle;
end $$;
select pg_temp.en(-58.400, 60);
update visit set status = 'done', checkout_at = now() where route_order = 1;
do $$ begin assert (select array_agg(plantilla order by id) from notification) = '{visita_en_camino,visita_llego,visita_encuesta}'; end $$;

-- Encuesta: como anónimo, una vez.
create temp table tk as select token from share_link; grant select on tk to anon;
set local role anon;
do $$ declare t text := (select token from tk); begin
  assert (public_visit_survey(t)->>'ask')::boolean;
  assert not public_rate(t, 9) and not public_rate('inventado', 5);
  assert public_rate(t, 4, ' Muy amable '), 'no guardó la nota';
  assert not public_rate(t, 1), 'calificó dos veces';
  assert public_visit_survey(t)->>'rating' = '4';
end $$;
reset role;
do $$ begin assert (select rating = 4 and rating_comment = 'Muy amable' from visit where route_order = 1); end $$;
rollback;
