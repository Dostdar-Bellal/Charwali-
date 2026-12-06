\set ON_ERROR_STOP on
-- Nur für eine isolierte Testdatenbank mit den Migrationen bis 202612050011.
create temporary table testkonten (nr integer, id uuid primary key default gen_random_uuid());
insert into testkonten(nr) select generate_series(1,5);

insert into auth.users(id) select id from testkonten where nr <= 3;
insert into public.charwali_profile(id,spieler_name)
select id, 'Startguthaben Bestand '||nr from testkonten where nr <= 4;
insert into public.spielstaende(id,spielstand,aktualisiert_am)
select id,jsonb_build_object('token',case when nr=2 then 0 else 47 end,'bestand',true),
  '2026-01-01 12:00:00+00'::timestamptz from testkonten where nr in (2,3);

insert into public.charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
select gen_random_uuid(),1,gen_random_uuid(),id,20,1 from testkonten where nr=3;

create temporary table konten_vorher as select * from auth.users;
create temporary table profile_vorher as select * from public.charwali_profile;
create temporary table staende_vorher as select * from public.spielstaende;
create temporary table gebuehren_vorher as select * from public.charwali_gebuehrenbuchungen;

\ir ../../supabase/migrations/202612060001_charwali_startguthaben_und_ersatzbereitschaft.sql

do $$
begin
  assert not exists (select * from konten_vorher except select * from auth.users);
  assert not exists (select * from profile_vorher except select * from public.charwali_profile);
  assert not exists (select * from staende_vorher except select * from public.spielstaende);
  assert not exists (select * from gebuehren_vorher except select * from public.charwali_gebuehrenbuchungen);
  assert (select spielstand='{"token":100}' from public.spielstaende
    where id=(select id from testkonten where nr=1));
  assert not exists (select from public.spielstaende where id=(select id from testkonten where nr=4));
end
$$;

begin;
insert into auth.users(id) select id from testkonten where nr=5;
insert into public.charwali_profile(id,spieler_name)
select id,'Startguthaben Testregistrierung' from testkonten where nr=5;
commit;

do $$
begin
  assert (select count(*)=1 from public.spielstaende
    where id=(select id from testkonten where nr=5) and spielstand='{"token":100}');
end
$$;

-- Erneutes Anlegen des Profils darf ein inzwischen verbrauchtes Guthaben nicht auffüllen.
update public.spielstaende set spielstand='{"token":0,"bestand":true}'
where id=(select id from testkonten where nr=5);
begin;
delete from public.charwali_profile where id=(select id from testkonten where nr=5);
insert into public.charwali_profile(id,spieler_name)
select id,'Startguthaben Testregistrierung erneut' from testkonten where nr=5;
commit;
do $$
begin
  assert (select spielstand='{"token":0,"bestand":true}' from public.spielstaende
    where id=(select id from testkonten where nr=5));
end
$$;
