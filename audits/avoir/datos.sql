-- 100 empresas, 10 teléfonos cada una, 2 días de historia (720 posiciones por día y equipo, como en producción).
\timing on
insert into auth.users (id) select md5('audit_u'||c||'_'||n)::uuid from generate_series(1,100) c, generate_series(0,10) n;
insert into public.company (id,name) select md5('audit_c'||c)::uuid, 'audit_empresa_'||c from generate_series(1,100) c;
insert into public.app_user (id,company_id,full_name,role) select md5('audit_u'||c||'_'||n)::uuid, md5('audit_c'||c)::uuid, 'audit_'||c||'_'||n, (case n when 0 then 'admin' else 'agent' end)::public.user_role from generate_series(1,100) c, generate_series(0,10) n;
insert into public.asset (id,company_id,alias,person_name) select md5('audit_a'||c||'_'||n)::uuid, md5('audit_c'||c)::uuid, 'A'||n, 'audit persona '||n from generate_series(1,100) c, generate_series(1,10) n;
insert into public.device (id,company_id,asset_id,kind,identifier,user_id) select md5('audit_d'||c||'_'||n)::uuid, md5('audit_c'||c)::uuid, md5('audit_a'||c||'_'||n)::uuid, 'app', 'audit-install-'||c||'-'||n, md5('audit_u'||c||'_'||n)::uuid from generate_series(1,100) c, generate_series(1,10) n;
alter table public.position disable trigger user;  -- la historia entra directa; la carga medida usa los triggers
insert into public.position (company_id,device_id,asset_id,ts,geom,speed)
  select d.company_id, d.id, d.asset_id, now()-make_interval(secs => 120*k+60), public.st_setsrid(public.st_makepoint(-58.4+0.0002*(k%200), -34.6+0.0001*(k%300)),4326)::public.geography, 20
    from public.device d, generate_series(1,1440) k where d.identifier like 'audit-%';
alter table public.position enable trigger user;
analyze;
