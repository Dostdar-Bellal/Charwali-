-- Historischer Test auf dem Migrationsstand der Tischreserve (202612060003).
begin;

insert into auth.users(id) values ('c1000000-0000-4000-8000-000000000001'),
  ('c1000000-0000-4000-8000-000000000002');
insert into public.charwali_administratoren values ('c1000000-0000-4000-8000-000000000001');
set local role authenticated;
set local request.jwt.claim.sub = 'c1000000-0000-4000-8000-000000000001';

insert into public.charwali_anzeigen (partner, medienart, medien_url, ziel_url, beginn, ende, aktiv) values
  ('Aktuell', 'bild', 'https://example.com/anzeige.png', 'https://example.com', now()-interval '1 hour', now()+interval '1 hour', true),
  ('Zukunft', 'video', 'https://example.com/spot.mp4', null, now()+interval '1 day', now()+interval '2 days', true),
  ('Abgelaufen', 'bild', 'https://example.com/anzeige.png', null, now()-interval '2 hours', now()-interval '1 hour', true),
  ('Deaktiviert', 'video', 'https://example.com/spot.mp4', null, now()-interval '1 hour', now()+interval '1 hour', false);

do $$
begin
  assert (select count(*)=4 from public.charwali_anzeigen);
  assert (select array_agg(partner)=array['Aktuell'] from public.charwali_lobby_anzeigen);
  begin
    update public.charwali_anzeigen set ziel_url='javascript:alert(1)' where partner='Aktuell';
    raise exception 'Unsicherer Link akzeptiert';
  exception when check_violation then null;
  end;
  begin
    update public.charwali_anzeigen set ende=beginn where partner='Aktuell';
    raise exception 'Ungültige Laufzeit akzeptiert';
  exception when check_violation then null;
  end;
end $$;

set local request.jwt.claim.sub = 'c1000000-0000-4000-8000-000000000002';
set local request.jwt.claims = '{"user_metadata":{"is_admin":true}}';
do $$
begin
  assert (select array_agg(partner)=array['Aktuell'] from public.charwali_anzeigen);
  update public.charwali_anzeigen set aktiv=false where partner='Aktuell';
  assert not found;
  begin
    insert into public.charwali_anzeigen (partner, medienart, medien_url, beginn, ende)
      values ('Unberechtigt', 'bild', 'https://example.com/spot.png', now(), now()+interval '1 hour');
    raise exception 'Unberechtigte Anlage akzeptiert';
  exception when insufficient_privilege then null;
  end;
  assert (public.charwali_gluecksrad_status() #>> '{werbung,token,aktiv}')::boolean is false;
  assert (public.charwali_gluecksrad_status() #>> '{werbung,gluecksrad,aktiv}')::boolean is false;
  assert not has_table_privilege('public.charwali_werbebelohnungen', 'insert,update,select');
end $$;

set local role anon;
do $$
begin
  assert not has_table_privilege('public.charwali_lobby_anzeigen', 'select');
  assert not has_table_privilege('public.charwali_anzeigen', 'select');
end $$;

set local role authenticated;
set local request.jwt.claim.sub = 'c1000000-0000-4000-8000-000000000001';
update public.charwali_anzeigen set aktiv=false where partner='Aktuell';
update public.charwali_anzeigen set aktiv=true where partner='Deaktiviert';
do $$
begin
  assert (select array_agg(partner)=array['Deaktiviert'] from public.charwali_lobby_anzeigen);
end $$;

reset role;
do $$
begin
  insert into public.charwali_werbebelohnungen
    (spieler_id, art, gebucht_am, anbieter, anbieter_ereignis_id)
    values ('c1000000-0000-4000-8000-000000000001', 'token', now(), 'test', 'ereignis');
  begin
    insert into public.charwali_werbebelohnungen
      (spieler_id, art, gebucht_am, anbieter, anbieter_ereignis_id)
      values ('c1000000-0000-4000-8000-000000000002', 'gluecksrad', now(), 'test', 'ereignis');
    raise exception 'Anbieterereignis kann mehrfach verwendet werden';
  exception when unique_violation then null;
  end;
  assert not exists (select from public.spielstaende
    where id in ('c1000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000002'));
end $$;

rollback;
