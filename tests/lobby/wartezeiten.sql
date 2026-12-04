begin;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000005';

do $$ begin
  assert exists (select from auth.users where id=auth.uid());
  assert (select spielstand from public.spielstaende where id=auth.uid()) = '{"token":215,"bestehend":true}';
  assert (select netto from public.charwali_gebuehrenbuchungen
    where hand_id='00000000-0000-4000-8000-000000000007') = 95;
  assert public.charwali_infovideo_status() = '{"abschnitt":4,"gewinn":10}';
  assert public.charwali_infovideo_drehen()->>'gewinn' = '10';
  assert public.charwali_gluecksrad_drehen('00000000-0000-4000-8000-000000000006')->>'gewinn' = '5';
  assert (select spielstand->>'token' from public.spielstaende where id=auth.uid()) = '215';
end $$;

insert into public.charwali_werbebelohnungen values (auth.uid(), 'gluecksrad', now() - interval '20 minutes');
set local role authenticated;
do $$
declare
  status jsonb := public.charwali_gluecksrad_status();
begin
  assert status->'werbung'->'token' =
    '{"aktiv":false,"wartezeitMinuten":15,"garantierteToken":10,"naechsteBelohnung":null}';
  assert status->'werbung'->'gluecksrad'->'aktiv' = 'false';
  assert status->'werbung'->'gluecksrad'->>'wartezeitMinuten' = '30';
  assert (status->'werbung'->'gluecksrad'->>'naechsteBelohnung')::timestamptz = now() + interval '10 minutes';
  assert (status->>'naechsterDreh')::timestamptz < now();
  assert public.charwali_gluecksrad_drehen(gen_random_uuid())->>'gewinn' is not null;
  assert public.charwali_gluecksrad_drehen(gen_random_uuid())->>'gewinn' is null;
  assert public.charwali_gluecksrad_status()->'werbung' = status->'werbung';
  assert not has_table_privilege('public.charwali_werbebelohnungen', 'select,insert,update,delete');
end $$;
reset role;

insert into public.charwali_werbebelohnungen values (auth.uid(), 'token', now() - interval '7 minutes');
set local role authenticated;
do $$
declare
  werbung jsonb := public.charwali_gluecksrad_status()->'werbung';
begin
  assert (werbung->'token'->>'naechsteBelohnung')::timestamptz = now() + interval '8 minutes';
  assert (werbung->'gluecksrad'->>'naechsteBelohnung')::timestamptz = now() + interval '10 minutes';
end $$;
set local request.jwt.claim.sub = '00000000-0000-4000-8000-000000000008';
do $$ begin
  assert public.charwali_gluecksrad_status()->'werbung'->'token'->>'naechsteBelohnung' is null;
  assert public.charwali_gluecksrad_status()->'werbung'->'gluecksrad'->>'naechsteBelohnung' is null;
end $$;
rollback;
