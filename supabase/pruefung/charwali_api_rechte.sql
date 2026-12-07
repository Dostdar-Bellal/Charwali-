-- Lesende Bestandsaufnahme. Liefert ausschließlich Katalogdaten.
begin read only;

-- Wirksame Rechte einschließlich Rollenvererbung und PUBLIC.
select r.rolname as rolle, c.oid::regclass as objekt, c.relkind,
  pg_get_userbyid(c.relowner) as eigentuemer, c.relrowsecurity, c.relforcerowsecurity, c.reloptions,
  array(select p from unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p
    where has_table_privilege(r.oid,c.oid,p)) as tabellenrechte,
  array(select format('%I:%s',a.attname,p)
    from pg_attribute a cross join unnest(array['SELECT','INSERT','UPDATE','REFERENCES']) p
    where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
      and has_column_privilege(r.oid,c.oid,a.attnum,p) and not has_table_privilege(r.oid,c.oid,p)
    order by a.attnum,p) as zusaetzliche_spaltenrechte
from pg_class c join pg_namespace n on n.oid=c.relnamespace
cross join pg_roles r
where n.nspname='public' and c.relkind in ('r','p','v','m','f')
  and r.rolname in ('anon','authenticated','service_role')
order by c.relname,rolle;

select r.rolname as rolle,c.oid::regclass as sequenz,pg_get_userbyid(c.relowner) as eigentuemer,
  array(select p from unnest(array['SELECT','USAGE','UPDATE']) p
    where has_sequence_privilege(r.oid,c.oid,p)) as rechte
from pg_class c join pg_namespace n on n.oid=c.relnamespace
cross join pg_roles r
where n.nspname='public' and c.relkind='S' and r.rolname in ('anon','authenticated','service_role')
order by c.relname,rolle;

select * from pg_policies where schemaname='public' order by tablename,policyname;

select p.oid::regprocedure as routine, pg_get_userbyid(p.proowner) as eigentuemer,
  p.prosecdef as security_definer,p.proconfig as konfiguration,
  has_function_privilege('anon',p.oid,'execute') as anon_execute,
  has_function_privilege('authenticated',p.oid,'execute') as authenticated_execute,
  has_function_privilege('service_role',p.oid,'execute') as service_role_execute
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' order by p.proname,p.oid;

select pg_get_userbyid(d.defaclrole) as erstellende_rolle,
  coalesce(n.nspname,'<global>') as schema,d.defaclobjtype,d.defaclacl
from pg_default_acl d left join pg_namespace n on n.oid=d.defaclnamespace
where d.defaclnamespace=0 or n.nspname='public'
order by erstellende_rolle,schema,d.defaclobjtype;

select r.rolname,r.rolsuper,r.rolbypassrls,r.rolcanlogin,
  has_schema_privilege(r.oid,'public','create') as public_create,
  array(select p.rolname from pg_roles p where p.oid<>r.oid and pg_has_role(r.oid,p.oid,'MEMBER')
    order by p.rolname) as mitgliedschaften
from pg_roles r where r.rolname in ('anon','authenticated','service_role','authenticator','supabase_admin');

rollback;
