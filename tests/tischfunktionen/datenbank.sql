\set ON_ERROR_STOP on
begin;

-- Die Testdatenbank muss einen freien Tisch 5 mit vier Sitzplätzen haben.
insert into public.charwali_profile(id,spieler_name) values
 ('50000000-0000-4000-8000-000000000010','Einladung Host'),
 ('50000000-0000-4000-8000-000000000011','Einladung Gast'),
 ('50000000-0000-4000-8000-000000000012','Einladung Andere');
insert into public.spielstaende(id,spielstand) values
 ('50000000-0000-4000-8000-000000000010','{"token":200}'),
 ('50000000-0000-4000-8000-000000000011','{"token":200}'),
 ('50000000-0000-4000-8000-000000000012','{"token":200}');
create temporary table einladung_test (code uuid, tisch uuid);
grant all on einladung_test to authenticated;

set local role authenticated;
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000010';
do $$
declare
  sitz record;
  code uuid;
begin
  for nummer in 1..4 loop
    select * into strict sitz from public.charwali_tisch_beitreten(nummer);
    code := (public.charwali_tischeinladung_erstellen(sitz.tisch_id,1)->>'code')::uuid;
    assert (select tisch_nummer=nummer and einsatz=(array[5,10,20,50])[nummer]
      from public.charwali_tischeinladung_anzeigen(code));
    assert public.charwali_spiel_aktion(sitz.tisch_id,null,'verlassen','{}')->>'erfolg'='true';
    assert not exists (select from public.charwali_tischeinladung_anzeigen(code));
  end loop;
end $$;
select * from public.charwali_tisch_beitreten(5);
insert into einladung_test
select (public.charwali_tischeinladung_erstellen(b.tisch_id,3)->>'code')::uuid,b.tisch_id
from public.charwali_tischbelegung() b where besetzt=1;

set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000012';
do $$
begin
  assert not has_table_privilege('public.charwali_tischeinladungen','select,update');
  assert not has_function_privilege('public.charwali_tisch_beitreten_ohne_reservierung(integer)','execute');
  assert not has_function_privilege('public.charwali_sortierfristen_abarbeiten()','execute');
  assert not has_function_privilege('public.charwali_spiel_aktion_vor_sortierfrist(uuid,bigint,text,jsonb)','execute');
  assert (select b.reserviert=3 from public.charwali_tischbelegung() b join einladung_test e on b.tisch_id=e.tisch);
  begin
    perform public.charwali_tisch_beitreten(5);
    assert false,'Nicht eingeladener Gast hat reservierten Platz erhalten';
  exception when raise_exception then
    assert sqlerrm like '%reserviert%';
  end;
end $$;

set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000011';
select * from public.charwali_tischeinladung_beitreten((select code from einladung_test));
select * from public.charwali_tischeinladung_beitreten((select code from einladung_test));
do $$ begin
  assert (select b.besetzt=2 and b.reserviert=2 from public.charwali_tischbelegung() b
    join einladung_test e on b.tisch_id=e.tisch);
end $$;

reset role;
update public.charwali_tischeinladungen set endet_am=clock_timestamp()-interval '1 second'
  where code=(select code from einladung_test);
set local role authenticated;
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000012';
do $$ begin
  assert not exists (select from public.charwali_tischeinladung_anzeigen((select code from einladung_test)));
  assert (select b.besetzt=2 and b.reserviert=0 from public.charwali_tischbelegung() b
    join einladung_test e on b.tisch_id=e.tisch);
  begin
    perform public.charwali_tischeinladung_beitreten((select code from einladung_test));
    assert false,'Abgelaufener Code ist noch gültig';
  exception when raise_exception then
    assert sqlerrm like '%nicht mehr gültig%';
  end;
end $$;
select * from public.charwali_tisch_beitreten(5);

reset role;
do $$
declare
  hand jsonb;
  entwurf jsonb;
  packs jsonb;
begin
  assert (select sum((spielstand->>'token')::integer)=600 from public.spielstaende
    where id::text like '50000000-0000-4000-8000-00000000001%');
  select jsonb_agg(k) into hand from (select k from public.charwali_deck() k
    order by (k->>'rang')::int desc limit 13) x;
  entwurf := jsonb_build_array(jsonb_build_array(hand->0,hand->1,hand->2,hand->3),
    '[]'::jsonb,'[]'::jsonb,'[]'::jsonb);
  assert public.charwali_tisch_autopacks(hand,entwurf)=entwurf;
  entwurf := jsonb_build_array('[]'::jsonb,jsonb_build_array(hand->4,hand->5,hand->6),
    jsonb_build_array(hand->7),'[]'::jsonb);
  packs := public.charwali_tisch_autopacks(hand,entwurf);
  assert packs->1=entwurf->1;
  assert (packs->2) @> (entwurf->2);
  assert (select count(distinct k->>'id')=12 from jsonb_array_elements(packs) p,jsonb_array_elements(p) k);
end $$;

-- Eine ausgeteilte Hand, ohne Browser und ohne weitere Einsatzbuchung.
insert into public.charwali_profile(id,spieler_name)
values ('50000000-0000-4000-8000-000000000013','Einladung Vierter');
insert into public.spielstaende(id,spielstand) values ('50000000-0000-4000-8000-000000000013','{"token":200}');
set local role authenticated;
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000013';
select * from public.charwali_tisch_beitreten(5);
reset role;

insert into public.charwali_spiele (tisch_id,phase,kartengeber_id,sortier_start,sortier_ende,spielstatus)
select tisch,'verteilen','50000000-0000-4000-8000-000000000010',
  clock_timestamp()-interval '1 second',clock_timestamp()+interval '89 seconds',
  '{"handId":"50000000-0000-4000-8000-000000000014","revision":4,"topf":400}'
from einladung_test;
with deck as (
  select k,row_number() over(order by (k->>'rang')::int desc,k->>'id') n from public.charwali_deck() k
)
insert into public.charwali_spieler_karten(tisch_id,spieler_id,karten)
select s.tisch_id,s.spieler_id,jsonb_agg(d.k order by d.n) from deck d
join public.charwali_sitzplaetze s on s.platz_nummer=(d.n-1)/13+1
join einladung_test e on s.tisch_id=e.tisch
group by s.tisch_id,s.spieler_id;
create temporary table vierling_test as
select jsonb_build_array((select jsonb_agg(k->>'id') from jsonb_array_elements(karten) with ordinality x(k,n)
  where n<=4),'[]'::jsonb,'[]'::jsonb,'[]'::jsonb) packs
from public.charwali_spieler_karten where spieler_id='50000000-0000-4000-8000-000000000010';
grant select on vierling_test to authenticated;

set local role authenticated;
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000010';
do $$ begin
  assert public.charwali_spiel_aktion((select tisch from einladung_test),4,'packs_speichern',
    jsonb_build_object('handId','50000000-0000-4000-8000-000000000014','packs',(select packs from vierling_test)))
    ->>'erfolg'='true';
end $$;
reset role;
update public.charwali_spiele set sortier_ende=clock_timestamp()-interval '1 second'
where tisch_id=(select tisch from einladung_test);
reset "request.jwt.claim.sub";
select public.charwali_sortierfristen_abarbeiten();
do $$ begin
  assert (select phase='runde' and spielstatus->>'topf'='400'
    from public.charwali_spiele where tisch_id=(select tisch from einladung_test));
  assert (select sortieren_fertig and jsonb_array_length(abgelegte_restkarten)=9 and packs-0='[[],[],[]]'
    from public.charwali_spieler_karten where spieler_id='50000000-0000-4000-8000-000000000010');
  assert (select count(*)=4 from public.charwali_spieler_karten
    where tisch_id=(select tisch from einladung_test) and sortieren_fertig);
  assert (select sum((spielstand->>'token')::integer)=800 from public.spielstaende
    where id::text like '50000000-0000-4000-8000-00000000001%');
end $$;

rollback;
