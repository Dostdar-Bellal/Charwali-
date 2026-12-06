insert into auth.users values ('00000000-0000-4000-8000-000000000003'), ('00000000-0000-4000-8000-000000000004');
insert into public.spielstaende values
  ('00000000-0000-4000-8000-000000000003', '{"token":0,"bestehend":true}', now()),
  ('00000000-0000-4000-8000-000000000004', '{"token":9223372036854775807}', now());

set role anon;
do $$
begin
  assert not has_function_privilege('public.charwali_infovideo_drehen()', 'execute');
  assert not has_function_privilege('public.charwali_infovideo_fortschritt_45s(integer)', 'execute');
end
$$;

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-4000-8000-000000000003';
do $$
declare
  abschnitt integer;
begin
  assert not has_function_privilege('public.charwali_infovideo_fortschritt(integer)', 'execute');
  assert not has_table_privilege('public.charwali_infovideo', 'select,insert,update,delete');
  assert public.charwali_infovideo_fortschritt_45s(4) = 0;
  assert public.charwali_infovideo_fortschritt_45s(0) = 0;
  assert public.charwali_infovideo_fortschritt_45s(1) = 0;
  assert public.charwali_infovideo_fortschritt_45s(2) = 0;
  begin
    perform public.charwali_infovideo_drehen();
    raise exception 'Video-Dreh wurde zu früh gewährt';
  exception when insufficient_privilege then null;
  end;

  for abschnitt in 1..4 loop
    perform pg_sleep(11.02);
    if abschnitt = 4 then
      assert public.charwali_infovideo_fortschritt_45s(abschnitt) = 3;
      perform pg_sleep(1);
    end if;
    assert public.charwali_infovideo_fortschritt_45s(abschnitt) = abschnitt;
    assert public.charwali_infovideo_fortschritt_45s(abschnitt) = abschnitt;
  end loop;
  assert public.charwali_infovideo_status() = '{"abschnitt":4,"gewinn":null}';
  assert public.charwali_gluecksrad_status()->'werbedrehAktiv' = 'false';
end
$$;

set request.jwt.claim.sub = '00000000-0000-4000-8000-000000000004';
do $$
begin
  assert public.charwali_infovideo_status() = '{"abschnitt":0,"gewinn":null}';
  assert public.charwali_infovideo_fortschritt_45s(4) = 0;
  begin
    perform public.charwali_infovideo_drehen();
    raise exception 'Video-Dreh eines fremden Kontos wurde gewährt';
  exception when insufficient_privilege then null;
  end;
end
$$;

reset role;
-- Synthetischer abgeschlossener Videobestand für den Rollback-Test.
insert into public.charwali_infovideo (spieler_id, abschnitt)
values ('00000000-0000-4000-8000-000000000004', 4);
set role authenticated;
do $$
begin
  begin
    perform public.charwali_infovideo_drehen();
    raise exception 'Ein ungültiger Guthabenstand wurde gebucht';
  exception when numeric_value_out_of_range then null;
  end;
  assert public.charwali_infovideo_status() = '{"abschnitt":4,"gewinn":null}';
end
$$;
