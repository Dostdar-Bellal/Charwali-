-- Nur in der isolierten Testdatenbank ausführen. Sämtliche Testbuchungen
-- werden am Ende zurückgerollt.
begin;

do $$
declare
  person uuid := gen_random_uuid();
  hand uuid := gen_random_uuid();
  tisch uuid := gen_random_uuid();
  ergebnis jsonb;
  topf integer := 20;
  bestand integer;
  bisher integer;
  r integer;
begin
  insert into public.spielstaende(id,spielstand) values (person,'{"token":80,"testfeld":"bleibt"}');

  -- Vier Gewinne zu fünf Token ergeben zusammen genau einen Token Gebühr.
  for r in 0..3 loop
    ergebnis := public.charwali_gewinn_buchen(tisch,jsonb_build_object(
      'handId',hand,'topf',topf,'einsatzProSpieler',5,'gebuehrProzent',5
    ),r,person,5);
    topf := topf-5;
    assert (ergebnis->>'gebuehr')::integer = (case when r=3 then 1 else 0 end);
    select (spielstand->>'token')::integer into bestand from public.spielstaende where id=person;
    select sum(gebuehr) into bisher from public.charwali_gebuehrenbuchungen where hand_id=hand;
    assert bestand+topf+bisher=100;
  end loop;

  -- Derselbe Buchungsschlüssel kann weder Gebühren noch Guthaben verdoppeln.
  begin
    perform public.charwali_gewinn_buchen(tisch,jsonb_build_object(
      'handId',hand,'topf',5,'einsatzProSpieler',5,'gebuehrProzent',5
    ),3,person,5);
    raise exception 'Die doppelte Buchung hätte fehlschlagen müssen.';
  exception when unique_violation then
    null;
  end;
  assert (select (spielstand->>'token')::integer=99 from public.spielstaende where id=person);
  assert (select sum(gebuehr)=1 and count(*)=4
    from public.charwali_gebuehrenbuchungen where hand_id=hand);

  -- Überzahlung wird vor Änderungen am Guthaben oder Buchungsjournal abgewiesen.
  begin
    perform public.charwali_gewinn_buchen(tisch,jsonb_build_object(
      'handId',gen_random_uuid(),'topf',5,'einsatzProSpieler',5,'gebuehrProzent',5
    ),0,person,6);
    raise exception 'Die Überzahlung hätte fehlschlagen müssen.';
  exception when raise_exception then
    if sqlerrm <> 'Ungültige Token-Abrechnung.' then raise; end if;
  end;
  assert (select (spielstand->>'token')::integer=99 from public.spielstaende where id=person);

  -- Eine vor der Migration gestartete Hand hat keinen Gebührenmarker.
  ergebnis := public.charwali_gewinn_buchen(tisch,'{"topf":20}',0,person,20);
  assert ergebnis is null;
  assert (select (spielstand->>'token')::integer=119 and spielstand->>'testfeld'='bleibt'
    from public.spielstaende where id=person);
  assert (select count(*)=4 from public.charwali_gebuehrenbuchungen where tisch_id=tisch);
  assert not has_table_privilege('authenticated','public.charwali_gebuehrenbuchungen','INSERT');
  assert not has_function_privilege('authenticated',
    'public.charwali_gewinn_buchen(uuid,jsonb,integer,uuid,bigint)','EXECUTE');
end
$$;

rollback;
