-- Im SQL-Editor als Projektadministrator ausführen und nur die Prüfmeldungen teilen.
-- Die E-Mail hier im SQL-Editor einsetzen, ohne die lokale Datei damit zu speichern.
begin read only;

do $$
declare
  konto_email constant text := 'HIER-KONTO-EMAIL-EINSETZEN';
  eingegebener_name constant text := 'Nasir60';
  konto_id uuid;
  profil_name text;
  token text;
begin
  if konto_email = 'HIER-KONTO-EMAIL-EINSETZEN' then
    raise notice 'Bitte zuerst die E-Mail-Adresse des bestehenden Kontos einsetzen.';
    return;
  end if;

  select u.id into strict konto_id from auth.users u where lower(u.email) = lower(konto_email);
  raise notice 'Auth-Konto eindeutig gefunden.';

  select p.spieler_name into profil_name from public.charwali_profile p where p.id = konto_id;
  raise notice 'Profil unter derselben ID: %. Name stimmt überein: %.',
    profil_name is not null,
    coalesce(normalize(btrim(profil_name)) = normalize(btrim(eingegebener_name)), false);
  raise notice 'Eingegebener Name liegt unter einer anderen Profil-ID: %.',
    exists (select from public.charwali_profile p
      where p.id <> konto_id and normalize(btrim(p.spieler_name)) = normalize(btrim(eingegebener_name)));

  select g.spielstand->>'token' into token from public.spielstaende g where g.id = konto_id;
  raise notice 'Token-Wert unter derselben ID vorhanden: %.', token is not null;

  perform set_config('request.jwt.claim.sub', konto_id::text, true);
  perform set_config('request.jwt.claims', jsonb_build_object('sub', konto_id, 'role', 'authenticated')::text, true);
  set local role authenticated;

  begin
    select p.spieler_name into profil_name from public.charwali_profile p where p.id = auth.uid();
    raise notice 'Spielername als authenticated lesbar: %.', profil_name is not null;
  exception when others then
    raise notice 'Namensabfrage als authenticated gescheitert. SQLSTATE %.', SQLSTATE;
  end;

  begin
    perform p.land_code, p.profilfoto from public.charwali_profile p where p.id = auth.uid();
    raise notice 'Optionale Profilspalten als authenticated abfragbar.';
  exception when others then
    raise notice 'Optionale Profilspalten nicht abfragbar. SQLSTATE %.', SQLSTATE;
  end;

  begin
    select g.spielstand->>'token' into token from public.spielstaende g where g.id = auth.uid();
    raise notice 'Token-Wert als authenticated lesbar: %.', token is not null;
  exception when others then
    raise notice 'Guthabenabfrage als authenticated gescheitert. SQLSTATE %.', SQLSTATE;
  end;

  reset role;
exception
  when no_data_found then raise notice 'Kein Auth-Konto für die eingegebene E-Mail gefunden.';
  when too_many_rows then raise notice 'Mehrere Auth-Konten für die eingegebene E-Mail gefunden.';
  when undefined_table or undefined_column then
    raise notice 'Basistabelle oder Basisspalte fehlt. SQLSTATE %.', SQLSTATE;
end
$$;

rollback;
