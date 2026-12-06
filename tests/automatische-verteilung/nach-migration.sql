do $$
declare
  tisch uuid := 'ce000000-0000-4000-8000-000000000001';
  rolle text;
begin
  assert auth.uid() is null;
  assert (select phase='verteilen' and aktuelle_runde=0 and spielstatus->>'revision'='239'
      and spielstatus->>'topf'='20' and spielstatus->>'einsatzGebucht'='true' and sortier_ende>sortier_start
      and spielstatus->>'handId'=(select spielstatus->>'handId' from test_verteilung.spiel)
    from public.charwali_spiele where tisch_id=tisch);
  assert (select count(*)=4 and bool_and(jsonb_array_length(karten)=13 and not sortieren_fertig
    and sortier_entwurf='[[],[],[],[]]') from public.charwali_spieler_karten where tisch_id=tisch);
  assert (select count(distinct k->>'id')=52 from public.charwali_spieler_karten
    cross join jsonb_array_elements(karten) k where tisch_id=tisch);
  assert not exists (
    select spieler_id from test_verteilung.sitze where tisch_id=tisch
    except select spieler_id from public.charwali_spieler_karten where tisch_id=tisch);
  assert (select count(*)=4 and bool_and(login is null) from test_verteilung.schreibkontext);
  assert exists (
    select from cron.job_run_details ausfuehrung join cron.job job using (jobid)
    where job.jobname='charwali-fristen' and ausfuehrung.status='succeeded'
      and ausfuehrung.start_time <= (select min(geschrieben_am) from test_verteilung.schreibkontext)
      and ausfuehrung.end_time >= (select max(geschrieben_am) from test_verteilung.schreibkontext)
  );
  assert (select definition=pg_get_functiondef('public.charwali_karten_austeilen(uuid,jsonb)'::regprocedure)
      from test_verteilung.altfunktion);
  foreach rolle in array array['anon','authenticated','service_role'] loop
    assert not has_function_privilege(rolle,'public.charwali_fristen_abarbeiten()','execute');
    assert not has_function_privilege(rolle,'public.charwali_gebuchte_hand_fortsetzen(uuid,bigint,boolean)','execute');
  end loop;
  assert not has_function_privilege('authenticated','public.charwali_karten_austeilen(uuid,jsonb)','execute');
  assert not has_table_privilege('authenticated','public.charwali_spieler_karten','insert,update,delete');
  assert not exists ((select * from test_verteilung.konten except select * from auth.users)
    union all (select * from auth.users except select * from test_verteilung.konten));
  assert not exists ((select * from test_verteilung.guthaben except select * from public.spielstaende)
    union all (select * from public.spielstaende except select * from test_verteilung.guthaben));
  assert not exists ((select * from test_verteilung.gebuehren except select * from public.charwali_gebuehrenbuchungen)
    union all (select * from public.charwali_gebuehrenbuchungen except select * from test_verteilung.gebuehren));
  assert not exists ((select * from test_verteilung.sitze except select * from public.charwali_sitzplaetze)
    union all (select * from public.charwali_sitzplaetze except select * from test_verteilung.sitze));
end
$$;

begin;
set local role authenticated;
set local request.jwt.claim.sub='cb000000-0000-4000-8000-000000000002';
do $$
begin
  assert (select count(*)=1 and bool_and(spieler_id=auth.uid()) from public.charwali_spieler_karten);
end
$$;
set local request.jwt.claim.sub='cb000000-0000-4000-8000-000000000005';
do $$
begin
  assert not exists (select from public.charwali_spieler_karten);
end
$$;
rollback;
