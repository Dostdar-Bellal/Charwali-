begin;

alter table public.charwali_profile add column land_code text
  check (land_code in (
    'AD', 'AE', 'AF', 'AG', 'AI', 'AL', 'AM', 'AO', 'AQ', 'AR', 'AS', 'AT', 'AU', 'AW', 'AX', 'AZ',
    'BA', 'BB', 'BD', 'BE', 'BF', 'BG', 'BH', 'BI', 'BJ', 'BL', 'BM', 'BN', 'BO', 'BQ', 'BR', 'BS',
    'BT', 'BV', 'BW', 'BY', 'BZ', 'CA', 'CC', 'CD', 'CF', 'CG', 'CH', 'CI', 'CK', 'CL', 'CM', 'CN',
    'CO', 'CR', 'CU', 'CV', 'CW', 'CX', 'CY', 'CZ', 'DE', 'DJ', 'DK', 'DM', 'DO', 'DZ', 'EC', 'EE',
    'EG', 'EH', 'ER', 'ES', 'ET', 'FI', 'FJ', 'FK', 'FM', 'FO', 'FR', 'GA', 'GB', 'GD', 'GE', 'GF',
    'GG', 'GH', 'GI', 'GL', 'GM', 'GN', 'GP', 'GQ', 'GR', 'GS', 'GT', 'GU', 'GW', 'GY', 'HK', 'HM',
    'HN', 'HR', 'HT', 'HU', 'ID', 'IE', 'IL', 'IM', 'IN', 'IO', 'IQ', 'IR', 'IS', 'IT', 'JE', 'JM',
    'JO', 'JP', 'KE', 'KG', 'KH', 'KI', 'KM', 'KN', 'KP', 'KR', 'KW', 'KY', 'KZ', 'LA', 'LB', 'LC',
    'LI', 'LK', 'LR', 'LS', 'LT', 'LU', 'LV', 'LY', 'MA', 'MC', 'MD', 'ME', 'MF', 'MG', 'MH', 'MK',
    'ML', 'MM', 'MN', 'MO', 'MP', 'MQ', 'MR', 'MS', 'MT', 'MU', 'MV', 'MW', 'MX', 'MY', 'MZ', 'NA',
    'NC', 'NE', 'NF', 'NG', 'NI', 'NL', 'NO', 'NP', 'NR', 'NU', 'NZ', 'OM', 'PA', 'PE', 'PF', 'PG',
    'PH', 'PK', 'PL', 'PM', 'PN', 'PR', 'PS', 'PT', 'PW', 'PY', 'QA', 'RE', 'RO', 'RS', 'RU', 'RW',
    'SA', 'SB', 'SC', 'SD', 'SE', 'SG', 'SH', 'SI', 'SJ', 'SK', 'SL', 'SM', 'SN', 'SO', 'SR', 'SS',
    'ST', 'SV', 'SX', 'SY', 'SZ', 'TC', 'TD', 'TF', 'TG', 'TH', 'TJ', 'TK', 'TL', 'TM', 'TN', 'TO',
    'TR', 'TT', 'TV', 'TW', 'TZ', 'UA', 'UG', 'UM', 'US', 'UY', 'UZ', 'VA', 'VC', 'VE', 'VG', 'VI',
    'VN', 'VU', 'WF', 'WS', 'XK', 'YE', 'YT', 'ZA', 'ZM', 'ZW'
  ));

-- ICU vergleicht Unicode-Namen ohne Beachtung der Groß-/Kleinschreibung,
-- erhält aber Akzentunterschiede. Der vorhandene Namensindex bleibt bestehen.
create collation public.charwali_spielername (provider = icu, locale = 'und-u-ks-level2', deterministic = false);

-- Unicode 15.0.0 Full Case Folding: mehrteilige Faltungen (Status F)
-- wie ß → ss ergänzen den ICU-Vergleich. Schlüssel sind dezimale Codepunkte.
create function public.charwali_spielername_schluessel(name text)
returns text language sql immutable strict parallel safe
set search_path = pg_catalog, pg_temp
as $$
  select normalize(string_agg(coalesce(faltung->>ascii(zeichen)::text, zeichen), '' order by n))
    from regexp_split_to_table(normalize(name), '') with ordinality as buchstaben(zeichen,n)
    cross join (values ('{
      "223":"ss", "304":"i̇", "329":"ʼn", "496":"ǰ", "912":"ΐ", "944":"ΰ",
      "1415":"եւ", "7830":"ẖ", "7831":"ẗ", "7832":"ẘ", "7833":"ẙ", "7834":"aʾ",
      "7838":"ss", "8016":"ὐ", "8018":"ὒ", "8020":"ὔ", "8022":"ὖ", "8064":"ἀι",
      "8065":"ἁι", "8066":"ἂι", "8067":"ἃι", "8068":"ἄι", "8069":"ἅι", "8070":"ἆι",
      "8071":"ἇι", "8072":"ἀι", "8073":"ἁι", "8074":"ἂι", "8075":"ἃι", "8076":"ἄι",
      "8077":"ἅι", "8078":"ἆι", "8079":"ἇι", "8080":"ἠι", "8081":"ἡι", "8082":"ἢι",
      "8083":"ἣι", "8084":"ἤι", "8085":"ἥι", "8086":"ἦι", "8087":"ἧι", "8088":"ἠι",
      "8089":"ἡι", "8090":"ἢι", "8091":"ἣι", "8092":"ἤι", "8093":"ἥι", "8094":"ἦι",
      "8095":"ἧι", "8096":"ὠι", "8097":"ὡι", "8098":"ὢι", "8099":"ὣι", "8100":"ὤι",
      "8101":"ὥι", "8102":"ὦι", "8103":"ὧι", "8104":"ὠι", "8105":"ὡι", "8106":"ὢι",
      "8107":"ὣι", "8108":"ὤι", "8109":"ὥι", "8110":"ὦι", "8111":"ὧι", "8114":"ὰι",
      "8115":"αι", "8116":"άι", "8118":"ᾶ", "8119":"ᾶι", "8124":"αι", "8130":"ὴι",
      "8131":"ηι", "8132":"ήι", "8134":"ῆ", "8135":"ῆι", "8140":"ηι", "8146":"ῒ",
      "8147":"ΐ", "8150":"ῖ", "8151":"ῗ", "8162":"ῢ", "8163":"ΰ", "8164":"ῤ",
      "8166":"ῦ", "8167":"ῧ", "8178":"ὼι", "8179":"ωι", "8180":"ώι", "8182":"ῶ",
      "8183":"ῶι", "8188":"ωι", "64256":"ff", "64257":"fi", "64258":"fl", "64259":"ffi",
      "64260":"ffl", "64261":"st", "64262":"st", "64275":"մն", "64276":"մե", "64277":"մի",
      "64278":"վն", "64279":"մխ"
    }'::jsonb)) as unicode(faltung)
$$;

create unique index charwali_spielername_eindeutig
  on public.charwali_profile (public.charwali_spielername_schluessel(spieler_name) collate public.charwali_spielername);

create function public.charwali_profil_pruefen()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  varianten constant text := U&'[\180B-\180D\180F\FE00-\FE0F\+0E0100-\+0E01EF]';
  sichtbar text;
begin
  if tg_op = 'UPDATE' then
    if new.spieler_name is not distinct from old.spieler_name
       and new.land_code is not distinct from old.land_code then
      return new;
    end if;
    if auth.uid() is not null and auth.uid() <> old.id then
      raise exception using errcode = '42501', message = 'Nur das eigene Profil kann bearbeitet werden.';
    end if;
    if exists (select 1 from public.charwali_sitzplaetze where spieler_id = old.id) then
      raise exception 'Bitte verlasse zuerst deinen Spieltisch.';
    end if;
    -- Bestandsnamen bleiben bei einer reinen Länderänderung unverändert.
    if new.spieler_name is not distinct from old.spieler_name then
      return new;
    end if;
  end if;

  new.spieler_name := normalize(regexp_replace(new.spieler_name collate pg_catalog."und-x-icu",
    '^[[:space:]]+|[[:space:]]+$', '', 'g'));
  sichtbar := regexp_replace(new.spieler_name, varianten, '', 'g');
  if sichtbar is null or sichtbar collate pg_catalog."und-x-icu" !~ U&'[^[:space:]\200C\200D]' then
    raise exception 'Bitte einen sichtbaren Spielernamen eingeben.';
  end if;

  if new.spieler_name collate pg_catalog."und-x-icu" ~
      U&'[\0001-\001F\007F-\009F\00AD\034F\061C\115F-\1160\17B4-\17B5\180E\200B\200E-\200F\2028-\202E\2060-\206F\3164\FEFF\FFA0\FFF0-\FFF8\+01BCA0-\+01BCA3\+01D173-\+01D17A\+0E0000-\+0E00FF\+0E01F0-\+0E0FFF]'
    or sichtbar collate pg_catalog."und-x-icu" ~
      U&'(^|[[:space:]\200C\200D])[\200C\200D]|[\200C\200D]([[:space:]]|$)'
    or new.spieler_name collate pg_catalog."und-x-icu" ~ ('(^|[[:space:]])' || varianten)
  then
    raise exception 'Der Spielername enthält unzulässige unsichtbare Zeichen.';
  end if;
  return new;
end
$$;

create trigger charwali_profil_pruefen
before insert or update of spieler_name, land_code on public.charwali_profile
for each row execute function public.charwali_profil_pruefen();

-- Der Beitritt und die Profiländerung serialisieren sich über dieselbe Profilzeile.
-- Ein Beitritt nach einer Namensänderung übernimmt auch bei konkurrierenden
-- Anfragen den aktuellen Namen statt eines älteren Werts aus der Sitzzuweisung.
create function public.charwali_sitz_profil_synchronisieren()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  aktueller_name text;
begin
  if new.spieler_id is not null then
    select spieler_name into aktueller_name
      from public.charwali_profile where id = new.spieler_id for no key update;
    if found then
      new.spieler_name := aktueller_name;
    end if;
  end if;
  return new;
end
$$;

create trigger charwali_sitz_profil_synchronisieren
before insert or update of spieler_id on public.charwali_sitzplaetze
for each row execute function public.charwali_sitz_profil_synchronisieren();

create function public.charwali_profil_speichern(p_spieler_name text, p_land_code text)
returns table (spieler_name text, land_code text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception using errcode = '42501', message = 'Bitte zuerst anmelden.';
  end if;
  return query
    update public.charwali_profile p
    set spieler_name = p_spieler_name, land_code = p_land_code
    where p.id = auth.uid()
    returning p.spieler_name, p.land_code;
  if not found then
    raise exception 'Kein Profil für dieses Konto gefunden.';
  end if;
end
$$;

revoke execute on function public.charwali_profil_pruefen() from public, anon, authenticated;
revoke execute on function public.charwali_sitz_profil_synchronisieren() from public, anon, authenticated;
revoke execute on function public.charwali_profil_speichern(text, text) from public, anon;
grant execute on function public.charwali_profil_speichern(text, text) to authenticated;

notify pgrst, 'reload schema';

commit;
