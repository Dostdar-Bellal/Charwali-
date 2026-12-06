insert into auth.users(id)
  select ('cd000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,4) n;
insert into public.charwali_profile(id,spieler_name)
  select id,'Löschtest '||right(id::text,1) from auth.users;
insert into public.charwali_administratoren values ('cd000000-0000-4000-8000-000000000001');
insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz)
  values ('ce000000-0000-4000-8000-000000000001',801,5,20);
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,spieler_name,status,bereit,zuletzt_aktiv)
  select 'ce000000-0000-4000-8000-000000000001',right(id::text,1)::int,id,spieler_name,
    'besetzt',true,clock_timestamp() from public.charwali_profile;
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,kartengeber_id,spielstatus)
  values ('ce000000-0000-4000-8000-000000000001','bereit',0,'cd000000-0000-4000-8000-000000000001','{"revision":7,"topf":0}');
insert into public.charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
  values (gen_random_uuid(),1,'ce000000-0000-4000-8000-000000000001','cd000000-0000-4000-8000-000000000001',20,1);

insert into public.charwali_tischkommunikation(tisch_id,spieler_id,spieler_name,empfang,art,nachricht,erstellt_am)
select v.tisch_id,'cd000000-0000-4000-8000-000000000001','Löschtest 1',v.empfang,art,inhalt,clock_timestamp()-vergangen
from (select tisch_id,array_agg(eintrittsnummer) empfang
  from public.charwali_sitzplaetze where tisch_id='ce000000-0000-4000-8000-000000000001' group by tisch_id) v
cross join (values
  (1,'chat','Beleg Chat',interval '1 minute'),
  (2,'smiley','😊',interval '1 minute'),
  (3,'chat','Parallele Meldung',interval '1 minute'),
  (4,'smiley','😢',interval '10 minutes'),
  (5,'smiley','❤️',interval '30 seconds'),
  (6,'chat','Alter Chat',interval '2 days'),
  (7,'chat','Frischer Chat',interval '23 hours')
) x(n,art,inhalt,vergangen) order by n;

set role authenticated;
set request.jwt.claim.sub='cd000000-0000-4000-8000-000000000002';
select public.charwali_tischkommunikation_melden('ce000000-0000-4000-8000-000000000001',1);
select public.charwali_tischkommunikation_melden('ce000000-0000-4000-8000-000000000001',2);
reset role;
reset request.jwt.claim.sub;

update public.charwali_tischkommunikation set erstellt_am=clock_timestamp() -
  case art when 'chat' then interval '2 days' else interval '10 minutes' end where id in (1,2);
update public.charwali_rueckmeldungen set erstellt_am=clock_timestamp()-interval '200 days',
  status=case when meldung_id=1 then 'offen' else 'in_bearbeitung' end;
insert into public.charwali_rueckmeldungen(spieler_id,spieler_name,kategorie,nachricht,status,erstellt_am)
  values ('cd000000-0000-4000-8000-000000000002','Löschtest 2','kritik','Erledigter Altbestand','erledigt',clock_timestamp()-interval '200 days');

-- Eine bereits laufende Hand ist Teil des Bestandsvergleichs.
insert into public.charwali_tische(id,tisch_nummer,einsatz,gruppenplatz)
  values ('ce000000-0000-4000-8000-000000000002',802,10,20);
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,kartengeber_id,spielstatus)
  values ('ce000000-0000-4000-8000-000000000002','runde',1,'cd000000-0000-4000-8000-000000000001',
    jsonb_build_object('handId',gen_random_uuid(),'revision',42,'topf',40,'einsatzGebucht',true,
      'aufdeckenBis',clock_timestamp()+interval '3 hours'));
