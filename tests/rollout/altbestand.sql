create role anon;
create role authenticated;
create role service_role;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$$;
grant usage on schema auth to authenticated, anon;
create publication supabase_realtime;
\ir ../gebuehren/basisschema.sql
insert into auth.users select ('a1000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,6) n;
insert into public.charwali_profile(id,spieler_name)
select id, (array['Nasir60','Bellal','Makay','Elham','Test 5','Test 6'])[right(id::text,1)::int] from auth.users;
insert into public.spielstaende(id,spielstand,aktualisiert_am)
select id,jsonb_build_object('token',x.token,'altbestand',id),'2026-01-03T08:00:00Z'::timestamptz
from auth.users join (values (1,75),(2,50),(3,75),(4,70),(5,100),(6,100)) x(n,token) on n=right(id::text,1)::int;
insert into public.charwali_tische(tisch_nummer,einsatz)
select n,e from unnest(array[5,10,20,50,100]) with ordinality as x(e,n);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer)
select id,n from public.charwali_tische cross join generate_series(1,4) n;
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,spielstatus)
select id, case tisch_nummer when 1 then 'neuerGeber' else 'runde' end, 0,
  '{"ziehungen":[1,2,3,4],"gleichstandSpieler":[],"kartengeber":"Makay","revision":7,"runde":0}'
from public.charwali_tische where tisch_nummer in (1,2);
update public.charwali_sitzplaetze s set spieler_id=f.id, spieler_name=f.spieler_name, status='besetzt',
  zuletzt_aktiv=now()-interval '30 days'
from public.charwali_tische t, public.charwali_profile f
where t.tisch_nummer=2 and s.tisch_id=t.id and s.platz_nummer=right(f.id::text,1)::int;
create schema test_rollout;
create table test_rollout.guthaben as select * from spielstaende;
