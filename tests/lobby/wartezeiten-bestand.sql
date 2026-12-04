-- Altbestand vor der neuen Migration.
insert into auth.users values ('00000000-0000-4000-8000-000000000005');
insert into public.spielstaende values
  ('00000000-0000-4000-8000-000000000005', '{"token":215,"bestehend":true}', now());
insert into public.charwali_gluecksrad_gewinne (spieler_id, anfrage_id, token, gebucht_am) values
  ('00000000-0000-4000-8000-000000000005', '00000000-0000-4000-8000-000000000006', 5,
   now() - interval '13 hours');
insert into public.charwali_infovideo (spieler_id, abschnitt, gewinn, gebucht_am) values
  ('00000000-0000-4000-8000-000000000005', 4, 10, now());
insert into public.charwali_gebuehrenbuchungen (hand_id, runde, tisch_id, gewinner_id, brutto, gebuehr)
values ('00000000-0000-4000-8000-000000000007', 1, '00000000-0000-4000-8000-000000000009',
  '00000000-0000-4000-8000-000000000005', 100, 5);

set request.jwt.claim.sub = '00000000-0000-4000-8000-000000000005';
do $$ begin
  assert (public.charwali_gluecksrad_status()->>'naechsterDreh')::timestamptz > now();
end $$;
