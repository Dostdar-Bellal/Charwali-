\set ON_ERROR_STOP on
begin;

create function pg_temp.konto(n integer) returns uuid language sql immutable as $$
  select ('70000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$$;
create function pg_temp.als_konto(n integer) returns void language sql as $$
  select set_config('request.jwt.claim.sub',pg_temp.konto(n)::text,true)
$$;
create function pg_temp.naechster(p_tisch uuid,p_absent uuid[]) returns void language plpgsql as $$
declare
  s jsonb;
  am_zug uuid;
  a jsonb;
begin
  select spielstatus into s from public.charwali_spiele where tisch_id=p_tisch;
  am_zug := (s->'aufdeckReihenfolge'->>((s->>'aufdeckPosition')::int))::uuid;
  if am_zug=any(p_absent) then
    update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object(
      'aufdeckenBis',clock_timestamp()-interval '1 second') where tisch_id=p_tisch;
    -- The worker has no player identity.
    perform set_config('request.jwt.claim.sub','',true);
    perform public.charwali_fristen_abarbeiten();
  else
    perform set_config('request.jwt.claim.sub',am_zug::text,true);
    update public.charwali_spiele set spielstatus=spielstatus-'rundeStartetAm' where tisch_id=p_tisch;
    a := public.charwali_spiel_aktion(p_tisch,(s->>'revision')::bigint,'aufdecken','{}');
    assert (a->>'erfolg')::boolean, a::text;
  end if;
end
$$;

insert into public.charwali_tische(tisch_nummer,einsatz) values (1,5),(2,10),(3,20),(4,50),(5,100)
on conflict (tisch_nummer) do nothing;
update public.charwali_tische set wartung=false where tisch_nummer between 1 and 5;
insert into public.charwali_profile(id,spieler_name)
select pg_temp.konto(n),'Fristentest '||n from generate_series(1,26) n;
insert into public.spielstaende(id,spielstand)
select pg_temp.konto(n),jsonb_build_object('token',case when n=21 then 0 else 200 end,'bestehend',true)
from generate_series(1,26) n;
insert into public.charwali_sitzplaetze(tisch_id,platz_nummer)
select id,n from public.charwali_tische cross join generate_series(1,4)n
where tisch_nummer between 1 and 5 on conflict do nothing;
update public.charwali_sitzplaetze s set spieler_id=pg_temp.konto((t.tisch_nummer-1)*4+s.platz_nummer),
  spieler_name='Fristentest',status='besetzt',bereit=true,zuletzt_aktiv=clock_timestamp()
from public.charwali_tische t where s.tisch_id=t.id and t.tisch_nummer between 1 and 5;
insert into public.charwali_spiele(tisch_id,phase,kartengeber_id,aktuelle_runde,spielstatus)
select t.id,'runde',pg_temp.konto(t.tisch_nummer*4),0,jsonb_build_object(
  'handId',pg_temp.konto(100+t.tisch_nummer),'revision',1,'runde',0,'topf',4*t.einsatz,
  'einsatzProSpieler',t.einsatz,'aufdeckPosition',0,'aktuelleAufdeckungen','[]'::jsonb,
  'rundeErgebnisse','[]'::jsonb,'aufdeckReihenfolge',array(select pg_temp.konto(n)
    from generate_series((t.tisch_nummer-1)*4+1,t.tisch_nummer*4) n))
from public.charwali_tische t where t.tisch_nummer between 1 and 5;
with deck as (
  select k,row_number() over(order by (k->>'rang')::int desc,k->>'id') n from public.charwali_deck() k
), gruppen as (
  select (n-1)/13+1 platz, ((n-1)%13)/3 pack, jsonb_agg(k order by n) karten from deck group by 1,2
), haende as (
  select platz,jsonb_agg(karten order by pack) filter(where pack<4) packs from gruppen group by platz
)
insert into public.charwali_spieler_karten(tisch_id,spieler_id,karten,packs,sortieren_fertig)
select s.tisch_id,s.spieler_id,
  (select jsonb_agg(k order by n) from deck where (n-1)/13+1=s.platz_nummer),h.packs,true
from public.charwali_sitzplaetze s join haende h on h.platz=s.platz_nummer where s.spieler_id is not null;

do $$
declare
  t1 uuid := (select id from public.charwali_tische where tisch_nummer=1);
  t2 uuid := (select id from public.charwali_tische where tisch_nummer=2);
  t3 uuid := (select id from public.charwali_tische where tisch_nummer=3);
  t4 uuid := (select id from public.charwali_tische where tisch_nummer=4);
  t5 uuid := (select id from public.charwali_tische where tisch_nummer=5);
  zustand jsonb;
  antwort jsonb;
  erster_beleg jsonb;
  frist timestamptz;
  besitzer uuid;
  reihe integer;
begin
  assert (select (spielstatus->>'aufdeckenBis')::timestamptz>clock_timestamp() from public.charwali_spiele where tisch_id=t1);
  perform pg_temp.als_konto(2);
  antwort := public.charwali_spiel_aktion(t1,1,'aufdecken','{}');
  assert antwort->>'erfolg'='false';

  -- The strongest pack misses the window in each round. Keep three seats
  -- responsive and confirm the fourth warning within the original deadline.
  for reihe in 1..4 loop
    for zug in 1..4 loop
      perform pg_temp.naechster(t1,array[pg_temp.konto(1)]);
    end loop;
    select spielstatus into zustand from public.charwali_spiele where tisch_id=t1;
    assert (zustand->'verwarnungen'->>pg_temp.konto(1)::text)::integer=reihe;
    assert (zustand->'rundeErgebnisse'->-1->>'gewinnerId')::uuid<>pg_temp.konto(1);
  end loop;
  frist := (zustand->'rueckmeldungen'->>pg_temp.konto(1)::text)::timestamptz;
  assert frist>clock_timestamp()+interval '58 seconds';
  perform pg_temp.als_konto(22);
  assert (select ersatz_gesucht=1 from public.charwali_tischbelegung() where tisch_id=t1);
  perform public.charwali_ersatz_melden(t1);
  perform pg_temp.als_konto(1);
  antwort := public.charwali_spiel_aktion(t1,null,'anwesenheit_bestaetigen',
    jsonb_build_object('handId',pg_temp.konto(101)));
  assert antwort->>'erfolg'='true';
  assert (select spieler_id=pg_temp.konto(1) from public.charwali_sitzplaetze where tisch_id=t1 and platz_nummer=1);
  assert (select q.status='beendet' from public.charwali_ersatzwarteliste q where q.hand_id=pg_temp.konto(101));
  assert (select spielstand='{"token":200,"bestehend":true}' from public.spielstaende where id=pg_temp.konto(1));

  -- Two seats time out. First two eligible users are assigned in order.
  for i in 1..16 loop perform pg_temp.naechster(t2,array[pg_temp.konto(5),pg_temp.konto(6)]); end loop;
  perform pg_temp.als_konto(21);
  begin
    perform public.charwali_ersatz_melden(t2);
    assert false,'Nicht ausreichend Guthaben';
  exception when raise_exception then assert sqlerrm like '%Guthaben%'; end;
  perform pg_temp.als_konto(22);
  erster_beleg := public.charwali_ersatz_melden(t2);
  assert erster_beleg->>'erfolg'='true';
  assert (erster_beleg->>'meldung_nr')::bigint = (select q.meldung_nr
    from public.charwali_ersatzwarteliste q where q.hand_id=pg_temp.konto(102) and q.spieler_id=pg_temp.konto(22));
  assert public.charwali_ersatz_melden(t2)=erster_beleg;
  perform pg_temp.als_konto(23);
  perform public.charwali_ersatz_melden(t2);
  perform pg_temp.als_konto(24);
  perform public.charwali_ersatz_melden(t2);
  update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('rueckmeldungen',jsonb_build_object(
    pg_temp.konto(5),clock_timestamp()-interval '2 seconds',pg_temp.konto(6),clock_timestamp()-interval '1 second'))
    where tisch_id=t2;
  -- A deadline on its own must not release a seat while the pot is open.
  update public.charwali_spiele set spielstatus=jsonb_set(spielstatus,'{topf}','10') where tisch_id=t2;
  perform public.charwali_fristen_abarbeiten();
  assert (select spieler_id=pg_temp.konto(5) from public.charwali_sitzplaetze where tisch_id=t2 and platz_nummer=1);
  perform pg_temp.als_konto(22);
  assert public.charwali_ersatz_melden(t2)=erster_beleg;
  perform pg_temp.als_konto(26);
  begin
    perform public.charwali_ersatz_melden(t2);
    assert false,'Neue Ersatzmeldung nach Fristablauf angenommen';
  exception when raise_exception then assert sqlerrm like '%Vormerkfrist%'; end;
  update public.charwali_spiele set spielstatus=jsonb_set(
    jsonb_set(spielstatus,'{topf}','0'),array['rueckmeldungen',pg_temp.konto(6)::text],
    to_jsonb(clock_timestamp()+interval '1 minute')) where tisch_id=t2;
  perform set_config('request.jwt.claim.sub','',true);
  perform public.charwali_fristen_abarbeiten();
  assert (select spieler_id=pg_temp.konto(22) and not bereit
    from public.charwali_sitzplaetze where tisch_id=t2 and platz_nummer=1);
  assert (select spieler_id=pg_temp.konto(6)
    from public.charwali_sitzplaetze where tisch_id=t2 and platz_nummer=2);
  update public.charwali_spiele set spielstatus=jsonb_set(
    spielstatus,array['rueckmeldungen',pg_temp.konto(6)::text],
    to_jsonb(clock_timestamp()-interval '1 second')) where tisch_id=t2;
  perform public.charwali_fristen_abarbeiten();
  assert (select array_agg(spieler_id order by platz_nummer) from public.charwali_sitzplaetze where tisch_id=t2)
    = array[pg_temp.konto(22),pg_temp.konto(23),pg_temp.konto(7),pg_temp.konto(8)];
  assert (select phase='bereit' and not (spielstatus ? 'verwarnungen') from public.charwali_spiele where tisch_id=t2);
  assert (select count(*)=4 from public.spielstaende where id in (pg_temp.konto(22),pg_temp.konto(23),pg_temp.konto(5),pg_temp.konto(6))
    and spielstand->>'token'='200');
  assert (select count(*)=2 from public.charwali_ersatzwarteliste where hand_id=pg_temp.konto(102) and status='vermittelt');
  assert (select array_agg(spieler_id order by platz_nummer)=array[pg_temp.konto(22),pg_temp.konto(23)]
    from public.charwali_sitzplaetze where tisch_id=t2 and bereit);
  perform pg_temp.als_konto(22);
  begin
    perform public.charwali_tisch_beitreten(3);
    assert false,'Zweite Sitzbuchung möglich';
  exception when raise_exception then assert sqlerrm like '%anderen Spieltisch%'; end;

  -- One normal payout, then everybody misses round two. Book only the
  -- remaining 60 as a separately labeled fee and leave the prior award alone.
  for i in 1..4 loop perform pg_temp.naechster(t3,array[pg_temp.konto(9),pg_temp.konto(11),pg_temp.konto(12)]); end loop;
  assert (select spielstand->>'token'='219' from public.spielstaende where id=pg_temp.konto(10));
  for i in 1..4 loop perform pg_temp.naechster(t3,array[pg_temp.konto(9),pg_temp.konto(10),pg_temp.konto(11),pg_temp.konto(12)]); end loop;
  perform public.charwali_fristen_abarbeiten();
  assert (select count(*)=2 and sum(gebuehr)=61 from public.charwali_gebuehrenbuchungen where hand_id=pg_temp.konto(103));
  assert (select brutto=60 and netto=0 and gewinner_id is null and grund='alle_aufdeckfristen_versaeumt'
    from public.charwali_gebuehrenbuchungen where hand_id=pg_temp.konto(103) and runde=2);
  assert (select spielstand->>'token'='219' from public.spielstaende where id=pg_temp.konto(10));
  assert not exists (select from public.charwali_sitzplaetze where tisch_id=t3 and spieler_id is not null);
  assert (select phase='bereit' from public.charwali_spiele where tisch_id=t3);
  assert exists (select from public.charwali_spielabschluesse where hand_id=pg_temp.konto(103));
  perform pg_temp.als_konto(25);
  insert into auth.users(id) values(pg_temp.konto(25));
  insert into public.charwali_administratoren values(pg_temp.konto(25));
  assert exists (select from jsonb_array_elements(public.charwali_administration()->'buchungen') b
    where b->>'grund'='alle_aufdeckfristen_versaeumt' and (b->>'gebuehr')::bigint=60);

  -- A missed standalone four-of-a-kind cannot win or block the next rounds.
  update public.charwali_spieler_karten h set packs=jsonb_build_array(
    (select jsonb_agg(k order by n) from jsonb_array_elements(h.karten) with ordinality x(k,n) where n<=4),
    '[]'::jsonb,'[]'::jsonb,'[]'::jsonb) where tisch_id=t4 and spieler_id=pg_temp.konto(13);
  for i in 1..4 loop perform pg_temp.naechster(t4,array[pg_temp.konto(13)]); end loop;
  assert (select phase='runde' and aktuelle_runde=1 from public.charwali_spiele where tisch_id=t4);
  assert (select jsonb_array_length(packs->1)=3 from public.charwali_spieler_karten where tisch_id=t4 and spieler_id=pg_temp.konto(13));
  for i in 1..12 loop perform pg_temp.naechster(t4,array[pg_temp.konto(13)]); end loop;
  update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('rueckmeldungen',jsonb_build_object(
    pg_temp.konto(13),clock_timestamp()-interval '1 second')) where tisch_id=t4;
  perform public.charwali_fristen_abarbeiten();
  assert (select count(spieler_id)=3 from public.charwali_sitzplaetze where tisch_id=t4);
  perform pg_temp.als_konto(14);
  assert public.charwali_tischeinladung_erstellen(t4,1) ? 'code';

  -- Late manual requests lose eligibility too, even without a worker call.
  select spielstatus into zustand from public.charwali_spiele where tisch_id=t5;
  besitzer := (zustand->'aufdeckReihenfolge'->>0)::uuid;
  perform set_config('request.jwt.claim.sub',besitzer::text,true);
  update public.charwali_spiele set spielstatus=spielstatus||jsonb_build_object('aufdeckenBis',clock_timestamp()-interval '1 second')
    where tisch_id=t5;
  antwort := public.charwali_spiel_aktion(t5,(zustand->>'revision')::bigint,'aufdecken','{}');
  assert antwort->>'erfolg'='false';
  assert (select (spielstatus->'aktuelleAufdeckungen'->0->>'automatisch')::boolean from public.charwali_spiele where tisch_id=t5);
end
$$;

set local role authenticated;
do $$ begin
  assert not has_function_privilege('public.charwali_aufdecken(uuid,bigint,boolean)','execute');
  assert not has_function_privilege('public.charwali_fristen_abarbeiten()','execute');
  assert not has_function_privilege('public.charwali_spiel_aktion_vor_aufdeckfrist(uuid,bigint,text,jsonb)','execute');
  assert not has_table_privilege('public.charwali_ersatzwarteliste','select,update');
end $$;
reset role;

rollback;
