-- Fachliche Spielregression ausschließlich mit den künstlichen Guthaben.
begin;
do $$
declare
  tisch uuid := (select id from public.charwali_tische where tisch_nummer=1);
  spiel public.charwali_spiele%rowtype;
  person uuid;
  geber uuid;
  hand uuid;
  karten jsonb;
  packs jsonb;
  ergebnis jsonb;
  n integer;
begin
  for n in 1..4 loop
    person := ('a1000000-0000-4000-8000-00000000000'||n)::uuid;
    perform set_config('request.jwt.claim.sub',person::text,true);
    perform public.charwali_tisch_beitreten(1);
    update public.charwali_sitzplaetze set bereit=true where tisch_id=tisch and spieler_id=person;
  end loop;
  perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000001',true);
  for n in 1..20 loop
    select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
    exit when spiel.phase='neuerGeber';
    ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'ziehen','{}');
    assert ergebnis->>'erfolg'='true', ergebnis::text;
  end loop;
  select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
  assert spiel.phase='neuerGeber';
  assert (spiel.spielstatus->>'topf')::int=20 and (spiel.spielstatus->>'einsatzGebucht')::boolean;
  assert (select sum((spielstand->>'token')::int)=450 from public.spielstaende);
  hand := (spiel.spielstatus->>'handId')::uuid;
  perform set_config('request.jwt.claim.sub',spiel.kartengeber_id::text,true);
  ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'verteilen','{}');
  assert ergebnis->>'erfolg'='true', ergebnis::text;
  assert (select count(*)=52 and count(distinct k->>'id')=52
    from public.charwali_spieler_karten h, jsonb_array_elements(h.karten) k where h.tisch_id=tisch);
  -- Nur im SQL-Test die Austeilanimation überspringen.
  update public.charwali_spiele set sortier_start=clock_timestamp() where tisch_id=tisch;
  for person, karten in select h.spieler_id,h.karten from public.charwali_spieler_karten h where h.tisch_id=tisch loop
    select jsonb_agg(ids order by public.charwali_pack_wert(pack) desc) into packs
    from (
      select jsonb_agg(k order by i) as pack, jsonb_agg(k->>'id' order by i) as ids
      from jsonb_array_elements(karten) with ordinality as x(k,i) where i<=12 group by (i-1)/3
    ) p;
    perform set_config('request.jwt.claim.sub',person::text,true);
    select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
    ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'packs_speichern',
      jsonb_build_object('handId',hand,'packs',packs));
    assert ergebnis->>'erfolg'='true', ergebnis::text;
  end loop;

  for n in 1..16 loop
    -- Nur in der SQL-Testtransaktion die UI-Anzeigepause überspringen.
    update public.charwali_spiele set spielstatus=spielstatus-'rundeStartetAm' where tisch_id=tisch;
    select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
    assert spiel.phase='runde';
    person := (spiel.spielstatus->'aufdeckReihenfolge'->>((spiel.spielstatus->>'aufdeckPosition')::int))::uuid;
    perform set_config('request.jwt.claim.sub',person::text,true);
    ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'aufdecken','{}');
    assert ergebnis->>'erfolg'='true', ergebnis::text;
  end loop;
  select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
  assert spiel.phase='auswertung' and (spiel.spielstatus->>'topf')::int=0;
  assert (select count(*)=4 and sum(brutto)=20 and sum(gebuehr)=1
    from public.charwali_gebuehrenbuchungen where hand_id=hand);
  assert (select sum((spielstand->>'token')::int)=469 from public.spielstaende);
  geber := (spiel.spielstatus->'rundeErgebnisse'->-1->>'gewinnerId')::uuid;

  begin
    for person in select s.spieler_id from public.charwali_sitzplaetze s where s.tisch_id=tisch
      order by (s.spieler_id=geber)
    loop
      select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
      perform set_config('request.jwt.claim.sub',person::text,true);
      ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'weiterspielen',
        jsonb_build_object('handId',hand));
      assert ergebnis->>'erfolg'='true', ergebnis::text;
    end loop;
    assert (select phase='neuerGeber' and kartengeber_id=geber and (spielstatus->>'topf')::int=20
      from public.charwali_spiele where tisch_id=tisch);
    raise sqlstate 'PT400' using message='Nur den getesteten Zweig Weiter spielen zurückrollen';
  exception when sqlstate 'PT400' then null;
  end;

  select s.spieler_id into strict person from public.charwali_sitzplaetze s
    where s.tisch_id=tisch and s.spieler_id<>geber order by s.platz_nummer limit 1;
  select * into strict spiel from public.charwali_spiele where tisch_id=tisch;
  perform set_config('request.jwt.claim.sub',person::text,true);
  ergebnis := public.charwali_spiel_aktion(tisch,(spiel.spielstatus->>'revision')::bigint,'verlassen','{}');
  assert ergebnis->>'erfolg'='true', ergebnis::text;
  assert not exists (select from public.charwali_sitzplaetze s where s.spieler_id=person);
  assert (select count(*)=1 from public.charwali_tisch_beitreten(1));
end $$;
rollback;
