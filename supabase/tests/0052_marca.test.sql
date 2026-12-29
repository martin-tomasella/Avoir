begin;
\ir fixtures.sql
select pg_temp.login('00000000-0000-0000-0000-0000000000b2');
set local role authenticated;
do $$ begin assert my_branding() = '{}', 'sin marca ve Avoir'; end $$;
reset role;
update company set settings = '{"branding": {"name": "Seguimiento Acme", "accent": "#ff0000", "domain": "acme.com"}}' where id = '00000000-0000-0000-0000-00000000000a';
set local role authenticated;
do $$ begin assert my_branding() = '{}', 'otra empresa no la ve'; end $$;
reset role;
update company set parent_id = '00000000-0000-0000-0000-00000000000a' where id = '00000000-0000-0000-0000-00000000000b';
set local role authenticated;
do $$ begin
  assert my_branding() = '{"name": "Seguimiento Acme", "accent": "#ff0000"}', 'hereda sin el dominio';
  assert (select count(*) from company) = 1, 'no ve la ficha del revendedor';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
update company set parent_id = null;
select company_branding_set('{"name": "Propia"}');
do $$ begin assert my_branding() = '{"name": "Propia"}', 'la propia gana'; end $$;
reset role;
do $$ begin
  assert (select parent_id is not null from company where id = '00000000-0000-0000-0000-00000000000b'), 'un admin no cambia su revendedor';
  perform private.notify('00000000-0000-0000-0000-00000000000b', 'alarma', 2, 't', 'd', 'k', null, now(), '[{"nombre":"x","email":"x@x.com"}]');
  assert notify_take()->0->>'marca' = 'Propia';
end $$;
rollback;
