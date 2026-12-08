do $$
begin
  assert (select count(*)=6 and sum((spielstand->>'token')::integer)=470 from public.spielstaende);
  assert (select bestand=test_api.bestand() from test_api.vorher);
end
$$;

begin;
-- Nach der Migration erhalten neue Objekte auch dann keine Client-Rechte,
-- wenn die Standard-ACL zuvor global und pro Schema weitreichend war.
create table public.charwali_test_neu(id bigint generated always as identity);
create function public.charwali_test_neu_funktion() returns integer language sql as 'select 1';
do $$
declare rolle text;
begin
  foreach rolle in array array['anon','authenticated'] loop
    assert not has_table_privilege(rolle,'public.charwali_test_neu','select,insert,update,delete,truncate,references,trigger');
    assert not has_sequence_privilege(rolle,'public.charwali_test_neu_id_seq','select,usage,update');
    assert not has_function_privilege(rolle,'public.charwali_test_neu_funktion()','execute');
    assert not has_function_privilege(rolle,'public.charwali_test_altrpc()','execute');
    assert not has_schema_privilege(rolle,'public','create');
  end loop;
end
$$;
set local role anon;
do $$
begin
  assert not has_any_column_privilege('public.spielstaende','select,insert,update,references');
  assert not has_function_privilege('public.charwali_lobby_tische()','execute');
end
$$;

reset role;
set local role authenticated;
set local request.jwt.claim.sub='a1000000-0000-4000-8000-000000000002';
do $$
declare
  tisch uuid := 'a2000000-0000-4000-8000-000000000001';
  anweisung text;
begin
  assert (select count(*)=1 and min((spielstand->>'token')::int)=20 from public.spielstaende);
  assert (select count(*)=1 and min(spieler_name)='Rechtetest 2' from public.charwali_profile);
  assert (select count(*)=0 from public.spielstaende where id='a1000000-0000-4000-8000-000000000003');
  foreach anweisung in array array[
    'update public.spielstaende set spielstand=''{ "token": 999 }'' where id=auth.uid()',
    'update public.spielstaende set spielstand=''{ "token": 999 }'' where id<>auth.uid()',
    'insert into public.spielstaende(id,spielstand) values (auth.uid(),''{}'')',
    'delete from public.spielstaende where id=auth.uid()',
    'truncate public.spielstaende',
    'update public.charwali_spieler_karten set karten=''[]''',
    'delete from public.charwali_spieler_karten where spieler_id=auth.uid()',
    'select geheim from public.charwali_private_karten',
    'insert into public.charwali_private_karten(geheim) values (''Test'')',
    'update public.charwali_profile set spieler_name=''Direkt'' where id=auth.uid()',
    'delete from public.charwali_profile where id=auth.uid()',
    'update public.charwali_sitzplaetze set spieler_id=null where spieler_id=auth.uid()',
    'select spielstand from public.charwali_test_altansicht',
    'select public.charwali_test_altrpc()',
    'select public.charwali_spiel_einsatz_buchen(null::uuid)',
    'select public.charwali_karten_austeilen(null::uuid,''[]'')',
    'select nextval(''public.charwali_eintrittsnummer'')'
  ] loop
    begin
      execute anweisung;
      raise exception 'Unberechtigte Anweisung erlaubt: %',anweisung;
    exception when insufficient_privilege then null;
    end;
  end loop;
  assert not has_any_column_privilege('public.charwali_profile','references');
  assert not has_table_privilege('public.charwali_profile','trigger');
  -- Profilpflege wird von einem Konto außerhalb des Tisches durchgeführt.
  perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000001',true);
  assert (select spieler_name='Sicherer Testname' and land_code='AF'
    from public.charwali_profil_speichern('Sicherer Testname','AF'));
  perform public.charwali_profilfoto_speichern('data:image/jpeg;base64,/9j/2Q==');
  assert (select profilfoto='data:image/jpeg;base64,/9j/2Q==' from public.charwali_profile);
  perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000002',true);
  assert (select profilfoto is null from public.charwali_profile);
  perform public.charwali_profilfoto_speichern(null);
  perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000001',true);
  assert (select profilfoto='data:image/jpeg;base64,/9j/2Q==' from public.charwali_profile);
  perform public.charwali_profilfoto_speichern(null);
  assert (select profilfoto is null from public.charwali_profile);
  perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-000000000002',true);
  update public.charwali_sitzplaetze set bereit=false where spieler_id=auth.uid();
  assert found;
  update public.charwali_sitzplaetze set bereit=false where spieler_id<>auth.uid();
  assert not found;
  update public.charwali_sitzplaetze set bereit=true,zuletzt_aktiv=clock_timestamp() where spieler_id=auth.uid();
  assert found;
  assert jsonb_array_length(public.charwali_lobby_tische())>0;
  assert public.charwali_spiel_aktion(tisch,7,'starten','{}')->>'erfolg'='true';
  assert public.charwali_spiel_aktion(tisch,8,'verteilen','{}')->>'erfolg'='true';
  assert (select count(*)=1 and min(jsonb_array_length(karten))=13
    from public.charwali_spieler_karten where tisch_id=tisch);
  assert (select count(*)=0 from public.charwali_spieler_karten where spieler_id<>auth.uid());
end
$$;
rollback;

do $$
begin
  assert (select bestand=test_api.bestand() from test_api.vorher);
end
$$;
