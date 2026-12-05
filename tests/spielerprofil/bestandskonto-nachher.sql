begin;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000060';
set local role authenticated;

do $$
begin
  assert public.charwali_ist_administrator();
  assert (select spieler_name = 'Nasir60' and land_code is null
    from public.charwali_profile where id = auth.uid());
  assert (select spieler_name = 'نصیر' and land_code = 'AF'
    from public.charwali_profil_speichern('نصیر', 'AF'));
  assert (select spieler_name = 'نصیر' and land_code = 'DE'
    from public.charwali_profil_speichern('نصیر', 'DE'));
  assert public.charwali_ist_administrator();
end
$$;

reset role;
do $$
begin
  assert (select count(*) = 1 from auth.users where id = auth.uid());
  assert (select spielstand = '{"token":480,"bestehend":true}'::jsonb
    and aktualisiert_am = '2026-12-01T10:00:00Z'::timestamptz
    from public.spielstaende where id = auth.uid());
  assert (select spieler_name = 'نصیر' and land_code = 'DE'
    from public.charwali_profile where id = auth.uid());
end
$$;
rollback;

delete from public.charwali_administratoren where spieler_id = '00000000-0000-4000-8000-000000000060';
delete from public.spielstaende where id = '00000000-0000-4000-8000-000000000060';
delete from public.charwali_profile where id = '00000000-0000-4000-8000-000000000060';
delete from auth.users where id = '00000000-0000-4000-8000-000000000060';
