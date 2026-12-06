begin;

create table public.charwali_tischkommunikation (
  id bigint generated always as identity primary key,
  tisch_id uuid not null references public.charwali_tische(id) on delete cascade,
  spieler_id uuid not null,
  spieler_name text not null,
  land_code text,
  empfang bigint[] not null,
  art text not null check (art in ('chat','smiley')),
  nachricht text not null,
  erstellt_am timestamptz not null default clock_timestamp()
);
create index charwali_tischkommunikation_tisch on public.charwali_tischkommunikation(tisch_id, id desc);
create index charwali_tischkommunikation_sender on public.charwali_tischkommunikation(spieler_id, art, erstellt_am desc);

create table public.charwali_rueckmeldungen (
  id bigint generated always as identity primary key,
  spieler_id uuid not null,
  spieler_name text not null,
  kategorie text not null check (kategorie in ('lob','kritik','vorschlag','technik','meldung')),
  nachricht text not null,
  erstellt_am timestamptz not null default clock_timestamp(),
  status text not null default 'offen' check (status in ('offen','in_bearbeitung','erledigt')),
  meldung_id bigint,
  unique (spieler_id, meldung_id)
);
create index charwali_rueckmeldungen_sender on public.charwali_rueckmeldungen(spieler_id, erstellt_am desc);

alter table public.charwali_tischkommunikation enable row level security;
alter table public.charwali_rueckmeldungen enable row level security;
revoke all on public.charwali_tischkommunikation, public.charwali_rueckmeldungen from public, anon, authenticated, service_role;
revoke all on sequence public.charwali_tischkommunikation_id_seq, public.charwali_rueckmeldungen_id_seq
  from public, anon, authenticated, service_role;

create function public.charwali_tischkommunikation_lesen(p_tisch uuid)
returns jsonb language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  with sitz as (
    select eintrittsnummer from public.charwali_sitzplaetze
    where tisch_id=p_tisch and platz_nummer between 1 and 4 and spieler_id=auth.uid()
  ), pause as (
    select exists (select from sitz) and not exists (
      select from public.charwali_spiele where tisch_id=p_tisch
      and public.charwali_tisch_freigebbar(phase,spielstatus) is not true
    ) as offen
  ), nachrichten as (
    select n.id::text, n.spieler_id, n.spieler_name, n.land_code, n.art, n.nachricht, n.erstellt_am
    from public.charwali_tischkommunikation n cross join sitz cross join pause
    where n.tisch_id=p_tisch and pause.offen and sitz.eintrittsnummer=any(n.empfang)
      and n.erstellt_am > statement_timestamp() - case n.art when 'smiley' then interval '5 minutes' else interval '24 hours' end
    order by n.id desc limit 50
  )
  select jsonb_build_object('offen',pause.offen,'serverzeit',statement_timestamp(),'nachrichten',
    coalesce((select jsonb_agg(to_jsonb(n) order by n.id::bigint) from nachrichten n),'[]'::jsonb))
  from pause
$$;

create function public.charwali_tischkommunikation_senden(p_tisch uuid, p_art text, p_nachricht text)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  person uuid := auth.uid();
  sitz public.charwali_sitzplaetze%rowtype;
  spiel public.charwali_spiele%rowtype;
  nachricht text := btrim(p_nachricht);
  zeit timestamptz;
begin
  if person is null then raise insufficient_privilege; end if;
  if p_art is null or p_art not in ('chat','smiley') or nachricht is null then
    raise exception 'Ungültige Nachricht.' using errcode='22023';
  end if;
  if p_art='smiley' and nachricht not in ('😊','😂','👍','👏','❤️','😮','😢') then
    raise exception 'Ungültiger Smiley.' using errcode='22023';
  end if;
  if p_art='chat' and (char_length(nachricht) not between 1 and 280
      or nachricht ~ '[[:cntrl:]]' or nachricht ~ U&'[\061C\200E\200F\202A-\202E\2066-\2069]' or nachricht ~* '(https?[:/]|www[.])') then
    raise exception 'Bitte 1 bis 280 Zeichen ohne Links oder Steuerzeichen eingeben.' using errcode='22023';
  end if;

  perform pg_advisory_xact_lock(1734592501,hashtext(person::text));
  if not exists (select from public.charwali_sitzplaetze where tisch_id=p_tisch and platz_nummer between 1 and 4 and spieler_id=person) then
    raise insufficient_privilege using message='Du brauchst einen Sitz an diesem Tisch.';
  end if;
  perform from public.charwali_tische where id=p_tisch and not wartung and not automatisch_inaktiv for update;
  if not found then raise insufficient_privilege using message='Dieser Tisch ist nicht verfügbar.'; end if;
  select * into spiel from public.charwali_spiele where tisch_id=p_tisch for update;
  select * into sitz from public.charwali_sitzplaetze where tisch_id=p_tisch and platz_nummer between 1 and 4 and spieler_id=person for update;
  if not found or sitz.eintrittsnummer is null then raise insufficient_privilege; end if;
  if spiel.id is not null and public.charwali_tisch_freigebbar(spiel.phase,spiel.spielstatus) is not true then
    raise exception 'Chat und Smileys sind zwischen den Händen verfügbar.';
  end if;

  zeit := clock_timestamp();
  if exists (select from public.charwali_tischkommunikation n
      where n.spieler_id=person and n.art=p_art
        and n.erstellt_am > zeit - case p_art when 'smiley' then interval '8 seconds' else interval '3 seconds' end)
      or (select count(*) from public.charwali_tischkommunikation n where n.spieler_id=person
        and n.art=p_art and n.erstellt_am > zeit - interval '1 minute') >= 8 then
    raise exception 'Bitte warte einen Moment, bevor du erneut sendest.' using errcode='P0001';
  end if;

  insert into public.charwali_tischkommunikation (tisch_id, spieler_id, spieler_name, land_code, empfang, art, nachricht, erstellt_am)
    select p_tisch, person, coalesce(sitz.spieler_name, 'Spieler'),
      (select land_code from public.charwali_profile where id=person),
      array(select eintrittsnummer from public.charwali_sitzplaetze where tisch_id=p_tisch and platz_nummer between 1 and 4 and eintrittsnummer is not null),
      p_art, nachricht, zeit;
end
$$;

create function public.charwali_feedback_senden(p_kategorie text, p_nachricht text)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  person uuid := auth.uid();
  name text;
  nachricht text := btrim(p_nachricht, E' \n\r\t');
begin
  select spieler_name into name from public.charwali_profile where id=person;
  if not found then raise insufficient_privilege; end if;
  if p_kategorie is null or p_kategorie not in ('lob','kritik','vorschlag','technik') or nachricht is null
      or char_length(nachricht) not between 1 and 2000 then
    raise exception 'Bitte Kategorie und Nachricht mit 1 bis 2.000 Zeichen eingeben.' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(1734592501,hashtext(person::text));
  if (select count(*) from public.charwali_rueckmeldungen where spieler_id=person
      and erstellt_am > clock_timestamp()-interval '1 hour') >= 5 then
    raise exception 'Das Stundenlimit für Rückmeldungen ist erreicht.';
  end if;
  insert into public.charwali_rueckmeldungen(spieler_id,spieler_name,kategorie,nachricht)
    values (person,name,p_kategorie,nachricht);
end
$$;

create function public.charwali_tischkommunikation_melden(p_tisch uuid,p_nachricht bigint)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  person uuid := auth.uid();
  meldung public.charwali_tischkommunikation%rowtype;
  name text;
begin
  if person is null then raise insufficient_privilege; end if;
  select n.* into meldung from public.charwali_tischkommunikation n
  join public.charwali_sitzplaetze s on s.tisch_id=n.tisch_id and s.eintrittsnummer=any(n.empfang)
  where n.tisch_id=p_tisch and n.id=p_nachricht and n.spieler_id<>person
    and s.platz_nummer between 1 and 4 and s.spieler_id=person
    and n.erstellt_am > statement_timestamp()-interval '24 hours';
  if not found then raise insufficient_privilege; end if;
  select spieler_name into strict name from public.charwali_profile where id=person;
  perform pg_advisory_xact_lock(1734592501,hashtext(person::text));
  if (select count(*) from public.charwali_rueckmeldungen where spieler_id=person and kategorie='meldung'
      and erstellt_am > clock_timestamp()-interval '1 hour') >= 10 then
    raise exception 'Das Stundenlimit für Meldungen ist erreicht.';
  end if;
  insert into public.charwali_rueckmeldungen(spieler_id,spieler_name,kategorie,nachricht,meldung_id)
    values (person,name,'meldung', format('%s · Tisch %s · %s: %s', meldung.erstellt_am at time zone 'UTC',
      (select tisch_nummer from public.charwali_tische where id=p_tisch),meldung.spieler_name,meldung.nachricht),meldung.id)
    on conflict (spieler_id,meldung_id) do nothing;
end
$$;

create function public.charwali_feedback_admin(p_vor_id bigint default null)
returns table (id text, erstellt_am timestamptz, spieler_name text, kategorie text, nachricht text, status text)
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if not public.charwali_ist_administrator() then raise insufficient_privilege; end if;
  return query select r.id::text,r.erstellt_am,r.spieler_name,r.kategorie,r.nachricht,r.status
    from public.charwali_rueckmeldungen r where p_vor_id is null or r.id<p_vor_id
    order by r.id desc limit 25;
end
$$;

create function public.charwali_feedback_status(p_id bigint,p_status text)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if not public.charwali_ist_administrator() then raise insufficient_privilege; end if;
  update public.charwali_rueckmeldungen set status=p_status where id=p_id;
end
$$;

-- Die Oberfläche braucht keine direkten Lese-/Schreibrechte an den Tabellen.
revoke all on function public.charwali_tischkommunikation_lesen(uuid),
  public.charwali_tischkommunikation_senden(uuid,text,text),
  public.charwali_tischkommunikation_melden(uuid,bigint), public.charwali_feedback_senden(text,text),
  public.charwali_feedback_admin(bigint), public.charwali_feedback_status(bigint,text) from public, anon, service_role;
grant execute on function public.charwali_tischkommunikation_lesen(uuid),
  public.charwali_tischkommunikation_senden(uuid,text,text),
  public.charwali_tischkommunikation_melden(uuid,bigint), public.charwali_feedback_senden(text,text),
  public.charwali_feedback_admin(bigint), public.charwali_feedback_status(bigint,text) to authenticated;

notify pgrst, 'reload schema';
commit;
