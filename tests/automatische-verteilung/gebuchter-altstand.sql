insert into auth.users(id)
  select ('cb000000-0000-4000-8000-00000000000' || n)::uuid from generate_series(1,5) n;
insert into public.charwali_profile(id,spieler_name)
  select id,case when right(id::text,1)='1' then 'Testgeber' else 'Verteiltest '||right(id::text,1) end from auth.users;

insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz)
  values ('ce000000-0000-4000-8000-000000000001',1,5,20);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,spieler_name,status,bereit,zuletzt_aktiv)
  select 'ce000000-0000-4000-8000-000000000001',right(id::text,1)::int,id,spieler_name,
    'besetzt',true,clock_timestamp()-interval '10 minutes'
  from public.charwali_profile where right(id::text,1) in ('1','2','3','4');
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,kartengeber_id,spielstatus)
  values ('ce000000-0000-4000-8000-000000000001','bereit',0,'cb000000-0000-4000-8000-000000000001','{"revision":237,"topf":0}');
set role authenticated;
set request.jwt.claim.sub='cb000000-0000-4000-8000-000000000001';
do $$
begin
  assert public.charwali_spiel_aktion('ce000000-0000-4000-8000-000000000001',237,'starten','{}')->>'erfolg'='true';
end
$$;
reset role;
reset request.jwt.claim.sub;

update public.charwali_spiele set aktualisiert_am=clock_timestamp()-interval '10 minutes'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
insert into public.charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
  values (gen_random_uuid(),1,'ce000000-0000-4000-8000-000000000001','cb000000-0000-4000-8000-000000000001',20,1);

create schema test_verteilung;
create table test_verteilung.konten as select * from auth.users;
create table test_verteilung.guthaben as select * from public.spielstaende;
create table test_verteilung.gebuehren as select * from public.charwali_gebuehrenbuchungen;
create table test_verteilung.sitze as select * from public.charwali_sitzplaetze;
create table test_verteilung.spiel as select * from public.charwali_spiele
  where tisch_id='ce000000-0000-4000-8000-000000000001';
create table test_verteilung.altfunktion as
  select pg_get_functiondef('public.charwali_karten_austeilen(uuid,jsonb)'::regprocedure) as definition;
create table test_verteilung.schreibkontext(spieler uuid, login uuid, geschrieben_am timestamptz);
create function test_verteilung.kontext_erfassen()
returns trigger language plpgsql
set search_path = pg_catalog, test_verteilung
as $$
begin
  insert into test_verteilung.schreibkontext
    values (new.spieler_id,auth.uid(),clock_timestamp());
  return new;
end
$$;
create trigger test_verteilung_kontext after insert on public.charwali_spieler_karten
  for each row execute function test_verteilung.kontext_erfassen();
