begin;
do $$
begin
  assert (select aktiv from public.charwali_anzeigen where partner='Altanzeige');
  assert not exists (select from public.charwali_lobby_anzeigen);
  assert not pg_has_role('anon', 'supabase_admin', 'MEMBER');
  assert not pg_has_role('authenticated', 'supabase_admin', 'MEMBER');
  assert (select count(*)=29 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname like 'charwali%' and has_function_privilege('authenticated',p.oid,'execute'));
  assert not has_function_privilege('service_role', 'public.charwali_anzeigen_admin()', 'execute');
  assert not has_function_privilege('service_role',
    'public.charwali_anzeigen_entwurf_speichern(uuid,text,text,text,text,timestamptz,timestamptz)', 'execute');
  begin
    update public.charwali_anzeigen set aktiv=true where partner='Altanzeige';
    raise exception 'Aktivierung war möglich';
  exception when check_violation then null;
  end;
end $$;

insert into public.charwali_administratoren(spieler_id)
values ('a1000000-0000-4000-8000-000000000001');
set local role anon;
do $$
begin
  assert not has_function_privilege('public.charwali_anzeigen_admin()', 'execute');
  assert not has_function_privilege('public.charwali_anzeigen_entwurf_speichern(uuid,text,text,text,text,timestamptz,timestamptz)', 'execute');
  assert not has_table_privilege('public.charwali_lobby_anzeigen', 'select');
end $$;

set local role authenticated;
set local request.jwt.claim.sub = 'a1000000-0000-4000-8000-000000000002';
set local request.jwt.claims = '{"user_metadata":{"admin":true,"role":"supabase_admin"}}';
do $$
begin
  assert not public.charwali_ist_administrator();
  assert (public.charwali_gluecksrad_status() #>> '{werbung,token,aktiv}')::boolean is false;
  assert (public.charwali_gluecksrad_status() #>> '{werbung,gluecksrad,aktiv}')::boolean is false;
  assert not has_table_privilege('public.charwali_werbebelohnungen', 'insert,update,select');
  begin
    perform public.charwali_administration(1);
    raise exception 'Finanzverwaltung war zugänglich';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.charwali_anzeigen_admin();
    raise exception 'Anzeigenverwaltung war zugänglich';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.charwali_anzeigen_entwurf_speichern(null, 'Ungültiger Zugriff', 'bild',
      'https://example.test/a.png', null, now(), now()+interval '1 day');
    raise exception 'Spieler konnte Anzeige schreiben';
  exception when insufficient_privilege then null;
  end;
end $$;

set local request.jwt.claim.sub = 'a1000000-0000-4000-8000-000000000001';
do $$
declare
  entwurf public.charwali_anzeigen;
begin
  assert public.charwali_ist_administrator();
  perform public.charwali_administration(1);
  assert not has_table_privilege('public.charwali_anzeigen', 'select,insert,update,delete,truncate,references,trigger');
  assert not has_table_privilege('public.charwali_lobby_anzeigen', 'select');
  assert (select count(*)=1 from public.charwali_anzeigen_admin() where partner='Altanzeige');
  select * into strict entwurf from public.charwali_anzeigen_entwurf_speichern(null, ' Test GmbH ', 'bild',
    'https://example.test/a.png', null, now(), now()+interval '1 day');
  assert entwurf.partner='Test GmbH' and not entwurf.aktiv;
  select * into strict entwurf from public.charwali_anzeigen_entwurf_speichern(entwurf.id, 'Test Bearbeitung', 'video',
    'https://example.test/b.mp4', 'https://example.test/', now(), now()+interval '1 day');
  assert entwurf.partner='Test Bearbeitung' and not entwurf.aktiv;
  begin
    perform public.charwali_anzeigen_entwurf_speichern(entwurf.id, 'Ungültig', 'bild',
      'http://example.test/a.png', null, now(), now()+interval '1 day');
    raise exception 'HTTP-Adresse wurde akzeptiert';
  exception when check_violation then null;
  end;
  begin
    perform public.charwali_anzeigen_entwurf_speichern(entwurf.id, 'Ungültig', 'bild',
      'https://example.test/a.png', null, now(), now());
    raise exception 'Ungültige Laufzeit wurde akzeptiert';
  exception when check_violation then null;
  end;
  begin
    perform public.charwali_anzeigen_entwurf_speichern(gen_random_uuid(), 'Unbekannt', 'bild',
      'https://example.test/a.png', null, now(), now()+interval '1 day');
    raise exception 'Unbekannte Anzeige wurde akzeptiert';
  exception when no_data_found then null;
  end;
end $$;
reset role;
do $$
begin
  assert (select count(*)=2 from public.charwali_anzeigen);
  assert not exists (select from public.charwali_lobby_anzeigen);
  assert (select bestand=test_api.bestand() from test_api.vorher);
end $$;
rollback;
