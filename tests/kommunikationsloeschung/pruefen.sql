create schema test_loeschung;
create function test_loeschung.spielbestand()
returns jsonb language sql stable as $$
  select jsonb_build_array(
    (select jsonb_agg(to_jsonb(k) order by id) from auth.users k),
    (select jsonb_agg(to_jsonb(p) order by id) from public.charwali_profile p),
    (select jsonb_agg(to_jsonb(g) order by id) from public.spielstaende g),
    (select jsonb_agg(to_jsonb(b) order by hand_id,runde) from public.charwali_gebuehrenbuchungen b),
    (select jsonb_agg(to_jsonb(s) order by id) from public.charwali_spiele s),
    (select jsonb_agg(to_jsonb(t) order by id) from public.charwali_tische t),
    (select jsonb_agg(to_jsonb(s) order by id) from public.charwali_sitzplaetze s),
    (select jsonb_agg(to_jsonb(k) order by tisch_id,spieler_id) from public.charwali_spieler_karten k)
  )
$$;
create table test_loeschung.vorher as select test_loeschung.spielbestand() as bestand;

-- Ein alter erledigter Fall erhält bei der Migration eine Schonfrist.
do $$
begin
  assert (select erledigt_am >= clock_timestamp()-interval '1 minute'
    from public.charwali_rueckmeldungen where nachricht='Erledigter Altbestand');
end
$$;

insert into public.charwali_rueckmeldungen(spieler_id,spieler_name,kategorie,nachricht,status)
select 'cd000000-0000-4000-8000-000000000002','Löschtest 2',kategorie,inhalt,'erledigt' from (values
  ('lob','Erledigtes Feedback'),
  ('meldung','Erledigte Meldung'),
  ('technik','Wiedereröffneter Fall')
) x(kategorie,inhalt);
update public.charwali_rueckmeldungen set erledigt_am=clock_timestamp()-interval '91 days'
  where nachricht in ('Erledigtes Feedback','Erledigte Meldung','Wiedereröffneter Fall');

set role authenticated;
set request.jwt.claim.sub='cd000000-0000-4000-8000-000000000001';
select public.charwali_feedback_status(
  (select id::bigint from public.charwali_feedback_admin() where nachricht='Wiedereröffneter Fall'),'in_bearbeitung');
reset role;
reset request.jwt.claim.sub;

do $$
declare rolle text;
begin
  foreach rolle in array array['anon','authenticated','service_role'] loop
    assert not has_function_privilege(rolle,'public.charwali_kommunikation_bereinigen()','execute');
    assert not has_table_privilege(rolle,'public.charwali_tischkommunikation','delete,truncate');
    assert not has_table_privilege(rolle,'public.charwali_rueckmeldungen','delete,truncate');
  end loop;
  assert (select erledigt_am is null and status='in_bearbeitung' from public.charwali_rueckmeldungen
    where nachricht='Wiedereröffneter Fall');
end
$$;

set role authenticated;
set request.jwt.claim.sub='cd000000-0000-4000-8000-000000000002';
do $$
begin
  begin
    delete from public.charwali_tischkommunikation where id=5;
    raise exception 'Spieler durfte fremde Inhalte löschen.';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.charwali_tischkommunikation_melden('ce000000-0000-4000-8000-000000000001',4);
    raise exception 'Abgelaufener Smiley durfte gemeldet werden.';
  exception when insufficient_privilege then null;
  end;
end
$$;
reset role;
reset request.jwt.claim.sub;
