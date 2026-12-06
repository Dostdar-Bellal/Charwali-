begin;
set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000041';
do $$
begin
  assert public.charwali_infovideo_status() = '{"abschnitt":4,"gewinn":5}';
  assert public.charwali_infovideo_drehen() = '{"gewinn":5}';
  assert public.charwali_infovideo_drehen() = '{"gewinn":5}';
end
$$;

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000042';
do $$ begin
  assert public.charwali_infovideo_status() = '{"abschnitt":4,"gewinn":null}';
end $$;

set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000043';
do $$ begin
  assert public.charwali_infovideo_status() = '{"abschnitt":0,"gewinn":null}';
  assert public.charwali_infovideo_fortschritt_45s(4) = 0;
  begin
    perform public.charwali_infovideo_drehen();
    raise exception 'Teilfortschritt hat einen Dreh freigeschaltet';
  exception when insufficient_privilege then null;
  end;
end $$;

reset role;
do $$ begin
  assert (select gewinn = 5 and gebucht_am = '2026-12-01 10:00+00'
    from public.charwali_infovideo where spieler_id = '00000000-0000-4000-8000-000000000041');
  assert (select count(*) = 3 and bool_and(aktualisiert_am = '2026-12-01 10:00+00'
    and spielstand = jsonb_build_object('token', case id when
      '00000000-0000-4000-8000-000000000041' then 105 else 100 end))
    from public.spielstaende where id in ('00000000-0000-4000-8000-000000000041',
      '00000000-0000-4000-8000-000000000042', '00000000-0000-4000-8000-000000000043'));
end $$;
rollback;
