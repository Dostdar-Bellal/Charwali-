insert into auth.users select ('a1000000-0000-4000-8000-00000000000'||n)::uuid from generate_series(1,6) n;
insert into public.charwali_profile(id,spieler_name,land_code)
select id, (array['Nasir60','Bellal','Makay','Elham','Test 5','Test 6'])[right(id::text,1)::int], 'DE'
from auth.users;
update public.spielstaende s set spielstand=jsonb_build_object('token',x.token,'bestand',s.id)
from (values (1,75),(2,50),(3,75),(4,70),(5,100),(6,100)) x(n,token) where right(s.id::text,1)::int=x.n;
update public.charwali_tische set wartung=tisch_nummer=1 where tisch_nummer in (1,2);
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,spielstatus)
select id, case tisch_nummer when 1 then 'neuerGeber' else 'runde' end, 0,
  '{"ziehungen":[1,2,3,4],"gleichstandSpieler":[],"kartengeber":"Makay","revision":7,"runde":0}'
from public.charwali_tische where tisch_nummer in (1,2);
-- Der alte, vor der Aufdeckfrist-Migration vorhandene Status hatte keine Frist.
update public.charwali_spiele set spielstatus=spielstatus-'aufdeckenBis';
update public.charwali_sitzplaetze s set spieler_id=f.id, spieler_name=f.spieler_name, status='besetzt',
  zuletzt_aktiv=now()-interval '30 days', eintrittsnummer=s.platz_nummer
from public.charwali_tische t, public.charwali_profile f
where t.tisch_nummer=2 and s.tisch_id=t.id and s.platz_nummer=right(f.id::text,1)::int;

create schema test_altblockaden;
create function test_altblockaden.bestand() returns jsonb language sql stable as $$
  select jsonb_build_array(
    (select jsonb_agg(to_jsonb(k) order by id) from auth.users k),
    (select jsonb_agg(to_jsonb(p) order by id) from public.charwali_profile p),
    (select jsonb_agg(to_jsonb(g) order by id) from public.spielstaende g),
    (select jsonb_agg(to_jsonb(b) order by hand_id,runde) from public.charwali_gebuehrenbuchungen b),
    (select jsonb_agg(to_jsonb(t) order by id) from public.charwali_tische t where tisch_nummer not in (1,2)),
    (select jsonb_agg(to_jsonb(g) order by g.id) from public.charwali_spiele g
      join public.charwali_tische t on t.id=g.tisch_id where tisch_nummer not in (1,2)),
    (select jsonb_agg(to_jsonb(s) order by s.id) from public.charwali_sitzplaetze s
      join public.charwali_tische t on t.id=s.tisch_id where tisch_nummer not in (1,2)))
$$;
insert into public.charwali_spiele(tisch_id,phase,aktuelle_runde,spielstatus)
select id,'runde',2,jsonb_build_object('handId',gen_random_uuid(),'topf',20,'einsatzGebucht',true,'revision',12)
from public.charwali_tische where tisch_nummer=4;
insert into public.charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
select (g.spielstatus->>'handId')::uuid,1,g.tisch_id,'a1000000-0000-4000-8000-000000000005',20,1
from public.charwali_spiele g where g.spielstatus ? 'handId';
create table test_altblockaden.vorher as select test_altblockaden.bestand() as bestand;
create table test_altblockaden.ziele as
select t.id, to_jsonb(t) as tisch, to_jsonb(g) as spiel,
  (select jsonb_agg(to_jsonb(s) order by s.platz_nummer) from public.charwali_sitzplaetze s where s.tisch_id=t.id) as sitze
from public.charwali_tische t join public.charwali_spiele g on g.tisch_id=t.id where t.tisch_nummer in (1,2);

set role authenticated;
set request.jwt.claim.sub = 'a1000000-0000-4000-8000-000000000001';
do $$
begin
  begin
    perform public.charwali_tisch_beitreten(3);
    raise exception 'Historische Blockierung fehlt.';
  exception when raise_exception then
    assert sqlerrm like 'Verlasse zuerst%', sqlerrm;
  end;
end $$;
reset role;
