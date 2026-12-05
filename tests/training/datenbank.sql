\set ON_ERROR_STOP on
begin;

insert into public.spielstaende values
 ('50000000-0000-4000-8000-000000000001', '{"token":0,"bestehend":true}', now()),
 ('50000000-0000-4000-8000-000000000002', '{"token":20,"bestehend":true}', now());

do $$
declare
  konto constant uuid := '50000000-0000-4000-8000-000000000001';
  hand uuid := gen_random_uuid();
  karten jsonb;
  entwurf jsonb;
  packs jsonb;
begin
  assert public.charwali_training_buchen(hand,1,konto,4) = 4;
  assert public.charwali_training_buchen(hand,1,konto,4) = 4;
  for i in 1..4 loop
    assert public.charwali_training_buchen(gen_random_uuid(),1,konto,1) = 1;
  end loop;
  assert public.charwali_training_buchen(gen_random_uuid(),1,konto,4) = 2;
  assert public.charwali_training_buchen(gen_random_uuid(),1,konto,1) = 0;
  assert (select spielstand from public.spielstaende where id=konto) = '{"token":10,"bestehend":true}';
  update public.charwali_trainingsgewinne set gebucht_am = clock_timestamp() - interval '24 hours 1 second'
    where hand_id=hand;
  assert public.charwali_training_buchen(gen_random_uuid(),1,konto,4) = 4;
  assert public.charwali_training_buchen(gen_random_uuid(),1,null,2) = 0;
  assert (select spielstand from public.spielstaende where id=konto) = '{"token":14,"bestehend":true}';
  assert (select spielstand from public.spielstaende where id<>konto and id::text like '50000000-%') =
    '{"token":20,"bestehend":true}';

  select jsonb_agg(k) into karten from (select k from public.charwali_deck() k
    order by k->>'id' limit 13) x;
  entwurf := jsonb_build_array(jsonb_build_array(karten->0,karten->1,karten->2),
    jsonb_build_array(karten->3), '[]'::jsonb, '[]'::jsonb);
  packs := public.charwali_training_autopacks(karten,entwurf);
  assert packs @> jsonb_build_array(entwurf->0);
  assert exists (select from jsonb_array_elements(packs) p where p @> (entwurf->1));
  assert (select count(distinct k->>'id') from jsonb_array_elements(packs) p, jsonb_array_elements(p) k) = 12;
  assert not exists (select from generate_series(0,2) n where
    public.charwali_pack_wert(packs->n) < public.charwali_pack_wert(packs->(n+1)));
  begin
    perform public.charwali_training_packs(karten,'[["fremd"],[],[],[]]',false);
    assert false, 'Fremde Karten wurden akzeptiert';
  exception when raise_exception then
    assert sqlerrm = 'Das Pack enthält eine fremde oder doppelte Karte.';
  end;
  begin
    perform public.charwali_training_packs(karten,jsonb_build_array(
      jsonb_build_array(karten->0->>'id', karten->0->>'id'), '[]'::jsonb, '[]'::jsonb, '[]'::jsonb),false);
    assert false, 'Doppelte Karten wurden akzeptiert';
  exception when raise_exception then
    assert sqlerrm = 'Das Pack enthält eine fremde oder doppelte Karte.';
  end;
  select jsonb_agg(k) into karten from (select k from public.charwali_deck() k
    order by (k->>'rang')::int desc limit 13) x;
  packs := public.charwali_training_autopacks(karten,'[[],[],[],[]]');
  assert jsonb_array_length(packs->0) = 4;
  assert packs - 0 = '[[],[],[]]';
  assert public.charwali_training_autopacks(karten,packs) = packs;
  assert public.charwali_training_packs(karten,jsonb_build_array(
    (select jsonb_agg(k->>'id') from jsonb_array_elements(packs->0) k), '[]'::jsonb, '[]'::jsonb, '[]'::jsonb),true) = packs;

end
$$;

set local role anon;
do $$ begin
  assert not has_function_privilege('public.charwali_training(text,uuid,integer,jsonb)', 'execute');
  assert not has_function_privilege('public.charwali_tischlaender(uuid)', 'execute');
end $$;

set local role authenticated;
set local request.jwt.claim.sub = '50000000-0000-4000-8000-000000000001';
do $$
declare
  status jsonb;
begin
  assert not has_table_privilege('public.charwali_trainingssitze', 'select,update');
  assert not has_table_privilege('public.charwali_trainingsgewinne', 'select,update,insert');
  assert not has_function_privilege('public.charwali_training_buchen(uuid,integer,uuid,integer)', 'execute');
  status := public.charwali_training('erstellen',null,2);
  assert status->'spiel'->>'phase' = 'trainingWarten';
  assert jsonb_array_length(status->'sitze') = 3;
  assert public.charwali_training('erstellen',null,1)->>'raum' = status->>'raum';
  assert public.charwali_training()->>'rest' = '0';
end $$;

rollback;
