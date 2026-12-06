begin;
insert into auth.users(id)
  select ('cb000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid from generate_series(1,7) n;
insert into public.charwali_profile(id,spieler_name,land_code)
  select id, case when id::text like '%0001' then 'Saida' else 'Kommunikation ' || right(id::text,1) end, 'AF'
  from auth.users where id::text like 'cb000000-%';
insert into public.charwali_administratoren values ('cb000000-0000-4000-8000-000000000007');

insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz) values
  ('ca000000-0000-4000-8000-000000000001',901,5,901),
  ('ca000000-0000-4000-8000-000000000002',902,10,902);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,spieler_name,status)
  select ('ca000000-0000-4000-8000-00000000000' || case when n=5 then 2 else 1 end)::uuid,
    case when n=5 then 1 else n end,id,spieler_name,'besetzt'
  from generate_series(1,5) n join public.charwali_profile
    on id=('cb000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid;
insert into public.charwali_spiele(tisch_id,phase) values ('ca000000-0000-4000-8000-000000000001','bereit');
set constraints charwali_startguthaben_anlegen immediate;
create temporary table kommunikation_guthaben as
  select * from public.spielstaende where id::text like 'cb000000-%';

set local role authenticated;
set local request.jwt.claim.sub = 'cb000000-0000-4000-8000-000000000001';
do $$
declare tisch uuid := 'ca000000-0000-4000-8000-000000000001';
begin
  assert not has_table_privilege('public.charwali_tischkommunikation', 'select, insert, update, delete');
  assert not has_table_privilege('public.charwali_rueckmeldungen', 'select, insert, update, delete');
  assert not has_function_privilege('anon','public.charwali_tischkommunikation_lesen(uuid)','execute');
  assert not has_function_privilege('anon','public.charwali_feedback_senden(text,text)','execute');
  perform public.charwali_tischkommunikation_senden(tisch,'chat','سلام، خوش آمدید! مرحبًا');
  perform public.charwali_tischkommunikation_senden(tisch,'smiley','😊');
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'smiley','😊');
    raise exception 'Spam wurde angenommen';
  exception when others then
    assert sqlerrm like 'Bitte warte%';
  end;
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'chat','https://example.com');
    raise exception 'Link wurde angenommen';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'chat',U&'abc\202Edef');
    raise exception 'Bidi-Steuerzeichen wurde angenommen';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'smiley','🎲');
    raise exception 'Beliebiges Symbol wurde angenommen';
  exception when invalid_parameter_value then null;
  end;
end
$$;

do $$
declare
  tisch uuid := 'ca000000-0000-4000-8000-000000000001';
  snapshot jsonb;
  meldung bigint;
begin
  for i in 1..4 loop
    perform set_config('request.jwt.claim.sub','cb000000-0000-4000-8000-00000000000' || i,true);
    snapshot := public.charwali_tischkommunikation_lesen(tisch);
    assert jsonb_array_length(snapshot->'nachrichten')=2;
    assert snapshot #>> '{nachrichten,0,nachricht}' = 'سلام، خوش آمدید! مرحبًا';
    assert snapshot #>> '{nachrichten,0,spieler_name}' = 'Saida';
    assert snapshot #>> '{nachrichten,0,land_code}' = 'AF';
    assert snapshot #>> '{nachrichten,1,nachricht}' = '😊';
  end loop;
  meldung := (snapshot #>> '{nachrichten,0,id}')::bigint;
  perform public.charwali_tischkommunikation_melden(tisch,meldung);
  perform public.charwali_tischkommunikation_melden(tisch,meldung);
  perform public.charwali_feedback_senden('lob','Gut gespielt!');
  perform public.charwali_feedback_senden('kritik','Mehr Kontrast');
  perform public.charwali_feedback_senden('vorschlag','پیشنهاد');
  perform public.charwali_feedback_senden('technik','Testproblem');
  begin
    perform public.charwali_feedback_admin();
    raise exception 'Private Rückmeldungen waren lesbar';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.charwali_feedback_status(1,'erledigt');
    raise exception 'Status war für Nicht-Administratoren änderbar';
  exception when insufficient_privilege then null;
  end;
  for i in 5..7 loop
    perform set_config('request.jwt.claim.sub','cb000000-0000-4000-8000-00000000000' || i,true);
    assert public.charwali_tischkommunikation_lesen(tisch)->'nachrichten' = '[]';
    begin
      perform public.charwali_tischkommunikation_senden(tisch,'chat','Fremder Tisch');
      raise exception 'Fremder Tisch war beschreibbar';
    exception when insufficient_privilege then null;
    end;
    begin
      perform public.charwali_tischkommunikation_melden(tisch,meldung);
      raise exception 'Fremde Nachricht war meldbar';
    exception when insufficient_privilege then null;
    end;
  end loop;
end
$$;

reset role;
update public.charwali_spiele set phase='runde'
  where tisch_id='ca000000-0000-4000-8000-000000000001';
set local role authenticated;
set local request.jwt.claim.sub = 'cb000000-0000-4000-8000-000000000002';
do $$
declare tisch uuid := 'ca000000-0000-4000-8000-000000000001';
begin
  assert public.charwali_tischkommunikation_lesen(tisch)->'nachrichten' = '[]';
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'chat','Laufende Hand');
    raise exception 'Chat war während der Hand verfügbar';
  exception when others then assert sqlerrm like '%zwischen den Händen%';
  end;
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'smiley','👍');
    raise exception 'Smiley war während der Hand verfügbar';
  exception when others then assert sqlerrm like '%zwischen den Händen%';
  end;
end
$$;

reset role;
update public.charwali_spiele
  set phase='bereit',spielstatus=jsonb_build_object('handId',gen_random_uuid(),'topf',20,'einsatzGebucht',true)
  where tisch_id='ca000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
declare tisch uuid := 'ca000000-0000-4000-8000-000000000001';
begin
  assert public.charwali_tischkommunikation_lesen(tisch)->'offen' = 'false';
  begin
    perform public.charwali_tischkommunikation_senden(tisch,'chat','Bereits gebuchter Einsatz');
    raise exception 'Chat war während einer bereits gebuchten Hand verfügbar';
  exception when others then assert sqlerrm like '%zwischen den Händen%';
  end;
end
$$;

reset role;
update public.charwali_spiele set phase='fertig',spielstatus='{"topf":0}'
  where tisch_id='ca000000-0000-4000-8000-000000000001';
set local role authenticated;
do $$
begin
  assert jsonb_array_length(public.charwali_tischkommunikation_lesen(
    'ca000000-0000-4000-8000-000000000001')->'nachrichten')=2;
end
$$;
reset role;
update public.charwali_sitzplaetze set spieler_id='cb000000-0000-4000-8000-000000000006'
  where tisch_id='ca000000-0000-4000-8000-000000000001' and platz_nummer=2;
set local role authenticated;
set local request.jwt.claim.sub = 'cb000000-0000-4000-8000-000000000006';
do $$
begin
  assert public.charwali_tischkommunikation_lesen('ca000000-0000-4000-8000-000000000001')->'nachrichten' = '[]';
end
$$;

set local request.jwt.claim.sub = 'cb000000-0000-4000-8000-000000000007';
do $$
declare meldung bigint;
begin
  assert (select count(*) from public.charwali_feedback_admin())=5;
  select id::bigint into meldung from public.charwali_feedback_admin() where kategorie='meldung';
  perform public.charwali_feedback_status(meldung,'in_bearbeitung');
  assert (select status from public.charwali_feedback_admin() where id=meldung::text)='in_bearbeitung';
  assert (select count(*) from public.charwali_feedback_admin(meldung))=0;
end
$$;

reset role;
do $$
begin
  assert (select count(*) from kommunikation_guthaben)=7;
  assert not exists (
    (select * from public.spielstaende where id::text like 'cb000000-%')
    except (select * from kommunikation_guthaben)
  );
  assert (select count(*) from public.spielstaende where id::text like 'cb000000-%')=7;
end
$$;
rollback;
