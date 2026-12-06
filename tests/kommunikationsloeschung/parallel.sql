begin;
set local application_name='charwali-loeschtest-parallel';
set local role authenticated;
set local request.jwt.claim.sub='cd000000-0000-4000-8000-000000000001';
do $$
begin
  assert public.charwali_spiel_aktion('ce000000-0000-4000-8000-000000000001',7,'starten','{}')->>'erfolg'='true';
end
$$;
-- Die Transaktion hält die beim Spielstart gesperrten Zeilen.
select pg_sleep(26);
rollback;
