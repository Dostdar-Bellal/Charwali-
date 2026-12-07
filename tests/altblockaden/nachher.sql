do $$
begin
  assert (select bestand=test_altblockaden.bestand() from test_altblockaden.vorher);
  assert (select count(*)=6 and sum((spielstand->>'token')::integer)=470 from public.spielstaende);
  assert (select count(*)=2 from public.charwali_tische
    where tisch_nummer in (1,2) and not wartung and not automatisch_inaktiv
      and public.charwali_tisch_vollstaendig_frei(id,now()));
  assert (select count(*)=2 from public.charwali_altblockaden_archiv a
    cross join jsonb_array_elements(a.bestand) b
    join test_altblockaden.ziele z on z.tisch=b->'tisch' and z.spiel=b->'spiel' and z.sitze=b->'sitze');
  assert not has_table_privilege('authenticated','public.charwali_altblockaden_archiv','select,update,insert,delete');
  assert not has_table_privilege('anon','public.charwali_altblockaden_archiv','select');
end $$;

begin;
set local role authenticated;
do $$
declare
  tisch uuid;
  person uuid;
  n integer;
  sitz record;
begin
  for n in 1..4 loop
    person := ('a1000000-0000-4000-8000-00000000000'||n)::uuid;
    perform set_config('request.jwt.claim.sub',person::text,true);
    select * into strict sitz from public.charwali_tisch_beitreten(1);
    tisch := sitz.tisch_id;
    assert sitz.platz_nummer=n;
    assert not exists (select from public.spielstaende where id<>person);
    assert not has_column_privilege('public.spielstaende','spielstand','update');
  end loop;
  for n in 1..4 loop
    perform set_config('request.jwt.claim.sub','a1000000-0000-4000-8000-00000000000'||n,true);
    assert public.charwali_spiel_aktion(tisch,(select (spielstatus->>'revision')::bigint from public.charwali_spiele where tisch_id=tisch),'verlassen','{}')->>'erfolg'='true';
  end loop;
  select * into strict sitz from public.charwali_tisch_beitreten(2);
  assert sitz.platz_nummer=1;
end $$;
rollback;
