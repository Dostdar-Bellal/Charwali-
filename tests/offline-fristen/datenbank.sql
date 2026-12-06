begin;
insert into auth.users(id)
  select ('cd000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid from generate_series(1,4) n;
insert into public.charwali_profile(id,spieler_name)
  select id,'Offline-Test ' || right(id::text,1) from auth.users where id::text like 'cd000000-%';
set constraints charwali_startguthaben_anlegen immediate;

insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz)
  values ('ce000000-0000-4000-8000-000000000001',801,5,801);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,spieler_name,status,bereit,zuletzt_aktiv)
  select 'ce000000-0000-4000-8000-000000000001',right(id::text,1)::int,id,spieler_name,'besetzt',true,
    clock_timestamp() - case when right(id::text,1)='3' then interval '61 seconds' else interval '58 seconds' end
  from public.charwali_profile where id::text like 'cd000000-%';

set local role authenticated;
set local request.jwt.claim.sub='cd000000-0000-4000-8000-000000000001';
update public.charwali_sitzplaetze set zuletzt_aktiv='2100-01-01' where spieler_id=auth.uid();
reset role;
select public.charwali_fristen_abarbeiten();
do $$
begin
  assert (select count(spieler_id) from public.charwali_sitzplaetze
    where tisch_id='ce000000-0000-4000-8000-000000000001')=3;
  assert (select zuletzt_aktiv between clock_timestamp()-interval '2 seconds' and clock_timestamp()
    from public.charwali_sitzplaetze where spieler_id='cd000000-0000-4000-8000-000000000001');
  assert (select count(*)=4 and bool_and(spielstand='{"token":100}')
    from public.spielstaende where id::text like 'cd000000-%');
end
$$;

update public.charwali_sitzplaetze s set spieler_id=p.id,spieler_name=p.spieler_name,
  status='besetzt',bereit=true,zuletzt_aktiv=clock_timestamp()
  from public.charwali_profile p where s.tisch_id='ce000000-0000-4000-8000-000000000001'
    and s.platz_nummer=3 and p.id='cd000000-0000-4000-8000-000000000003';
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,kartengeber_id,spielstatus)
  values ('ce000000-0000-4000-8000-000000000001','bereit',0,'cd000000-0000-4000-8000-000000000001','{"revision":7,"topf":0}');
set local role authenticated;
do $$
begin
  assert not has_function_privilege('authenticated','public.charwali_fristen_abarbeiten()','execute');
  assert not has_function_privilege('authenticated','public.charwali_gebuchte_hand_fortsetzen(uuid,bigint,boolean)','execute');
  assert public.charwali_spiel_aktion('ce000000-0000-4000-8000-000000000001',7,'starten','{}')->>'erfolg'='true';
end
$$;
reset role;

-- Variante eines Altstands ohne Revision und Einsatzkopie, aber mit belegter Hand-ID und vollständig gebuchtem Topf.
update public.charwali_spiele set spielstatus=spielstatus-'revision'-'einsatzProSpieler',
  aktualisiert_am=clock_timestamp()-interval '14 seconds'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
update public.charwali_sitzplaetze set zuletzt_aktiv=clock_timestamp()-interval '5 minutes'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
select set_config('charwali.test_hand', (select spielstatus->>'handId' from public.charwali_spiele
  where tisch_id='ce000000-0000-4000-8000-000000000001'), true);
select public.charwali_fristen_abarbeiten();
do $$
begin
  assert (select phase='neuerGeber' and spielstatus->>'topf'='20' from public.charwali_spiele
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(spieler_id)=4 from public.charwali_sitzplaetze
    where tisch_id='ce000000-0000-4000-8000-000000000001');
end
$$;

-- Ein widersprüchlicher historischer Topf wird weder verteilt noch aufgelöst.
update public.charwali_spiele set spielstatus=spielstatus||'{"topf":19}',
  aktualisiert_am=clock_timestamp()-interval '16 seconds'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
select public.charwali_fristen_abarbeiten();
do $$
begin
  assert (select phase='neuerGeber' and spielstatus->>'topf'='19' from public.charwali_spiele
    where tisch_id='ce000000-0000-4000-8000-000000000001');
end
$$;
update public.charwali_spiele set spielstatus=spielstatus||'{"topf":20}'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
select public.charwali_fristen_abarbeiten();
select public.charwali_fristen_abarbeiten();
do $$
begin
  assert (select phase='verteilen' and spielstatus->>'revision'='1' and spielstatus->>'topf'='20'
    and spielstatus->>'handId'=current_setting('charwali.test_hand') from public.charwali_spiele
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(*)=4 and bool_and(jsonb_array_length(karten)=13)
    from public.charwali_spieler_karten where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(distinct k->>'id')=52 from public.charwali_spieler_karten cross join jsonb_array_elements(karten) k
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(*)=4 and bool_and(spielstand->>'token'='95')
    from public.spielstaende where id::text like 'cd000000-%');
end
$$;

update public.charwali_spiele set sortier_ende=clock_timestamp()-interval '1 second'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
select public.charwali_fristen_abarbeiten();
do $$
begin
  assert (select phase='runde' and spielstatus ? 'aufdeckenBis' from public.charwali_spiele
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  for i in 1..4 loop
    update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('aufdeckenBis',clock_timestamp()-interval '1 second')
      where tisch_id='ce000000-0000-4000-8000-000000000001';
    perform public.charwali_fristen_abarbeiten();
  end loop;
  perform public.charwali_fristen_abarbeiten();
  assert (select phase='bereit' and spielstatus->>'topf'='0' from public.charwali_spiele
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(*)=1 and sum(gebuehr)=20 and bool_and(grund='alle_aufdeckfristen_versaeumt')
    from public.charwali_gebuehrenbuchungen where hand_id=current_setting('charwali.test_hand')::uuid);
  assert (select count(spieler_id)=0 from public.charwali_sitzplaetze
    where tisch_id='ce000000-0000-4000-8000-000000000001');
  assert (select count(*)=4 and bool_and(spielstand->>'token'='95')
    from public.spielstaende where id::text like 'cd000000-%');
end
$$;

set local role authenticated;
do $$
begin
  perform public.charwali_tisch_beitreten(801);
  perform public.charwali_tischkommunikation_senden('ce000000-0000-4000-8000-000000000001','chat','Hallo nach dem Spiel!');
  perform public.charwali_tischkommunikation_senden('ce000000-0000-4000-8000-000000000001','smiley','😊');
  assert jsonb_array_length(public.charwali_tischkommunikation_lesen('ce000000-0000-4000-8000-000000000001')->'nachrichten')=2;
end
$$;
reset role;

-- Ein gebuchter Gleichstand darf bei vollständiger Abwesenheit nicht stranden.
update public.charwali_sitzplaetze s set spieler_id=p.id,spieler_name=p.spieler_name,
  status='besetzt',bereit=true,zuletzt_aktiv=clock_timestamp()
  from public.charwali_profile p where s.tisch_id='ce000000-0000-4000-8000-000000000001'
    and s.platz_nummer=right(p.id::text,1)::int and p.id::text like 'cd000000-%';
update public.charwali_spiele set kartengeber_id='cd000000-0000-4000-8000-000000000001'
  where tisch_id='ce000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
declare tisch uuid := 'ce000000-0000-4000-8000-000000000001';
begin
  assert public.charwali_spiel_aktion(tisch,(select (spielstatus->>'revision')::bigint
    from public.charwali_spiele where tisch_id=tisch),'starten','{}')->>'erfolg'='true';
end
$$;
reset role;
update public.charwali_spiele g set phase='bereit',kartengeber_id=null,aktualisiert_am=clock_timestamp()-interval '61 seconds',
  spielstatus=g.spielstatus || jsonb_build_object('gleichstandSpieler',
    (select jsonb_agg(spieler_id order by platz_nummer) from public.charwali_sitzplaetze
      where tisch_id=g.tisch_id and platz_nummer in (1,2)))
  where tisch_id='ce000000-0000-4000-8000-000000000001';
select set_config('charwali.test_hand', (select spielstatus->>'handId' from public.charwali_spiele
  where tisch_id='ce000000-0000-4000-8000-000000000001'), true);
select public.charwali_fristen_abarbeiten();
do $$
declare tisch uuid := 'ce000000-0000-4000-8000-000000000001';
begin
  assert (select phase='bereit' and not (spielstatus ? 'ziehungen') from public.charwali_spiele where tisch_id=tisch);
  update public.charwali_sitzplaetze set zuletzt_aktiv=clock_timestamp()-interval '61 seconds' where tisch_id=tisch;
  for i in 1..16 loop
    update public.charwali_spiele set aktualisiert_am=clock_timestamp()-interval '61 seconds' where tisch_id=tisch;
    perform public.charwali_fristen_abarbeiten();
    exit when (select phase='neuerGeber' from public.charwali_spiele where tisch_id=tisch);
  end loop;
  assert (select phase='neuerGeber' and kartengeber_id in (
    'cd000000-0000-4000-8000-000000000001','cd000000-0000-4000-8000-000000000002')
    and spielstatus->>'handId'=current_setting('charwali.test_hand')
    from public.charwali_spiele where tisch_id=tisch);
  assert (select count(*)=4 and bool_and(spielstand->>'token'='90')
    from public.spielstaende where id::text like 'cd000000-%');
end
$$;

-- Ein berechtigter manueller Aufruf funktioniert vor der automatischen Frist.
select set_config('request.jwt.claim.sub',(select kartengeber_id::text from public.charwali_spiele
  where tisch_id='ce000000-0000-4000-8000-000000000001'),true);
set local role authenticated;
do $$
declare
  tisch uuid := 'ce000000-0000-4000-8000-000000000001';
  revision bigint;
begin
  select (spielstatus->>'revision')::bigint into revision from public.charwali_spiele where tisch_id=tisch;
  assert public.charwali_spiel_aktion(tisch,revision,'verteilen','{}')->>'erfolg'='true';
  assert public.charwali_spiel_aktion(tisch,revision,'verteilen','{}')->>'erfolg'='false';
end
$$;
rollback;
