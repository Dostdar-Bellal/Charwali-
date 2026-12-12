create schema charwali_konto;
revoke all on schema charwali_konto from public, anon, authenticated, service_role;
-- Authenticated needs schema usage to evaluate the restrictive policies.
grant usage on schema charwali_konto to authenticated;

create table charwali_konto.registrierungsnachweise (
  konto_id uuid not null references auth.users(id) on delete cascade,
  bedingungen_version text not null,
  volljaehrigkeit_bestaetigt boolean not null check (volljaehrigkeit_bestaetigt),
  bestaetigt_am timestamptz not null default clock_timestamp(),
  primary key (konto_id, bedingungen_version)
);
create table charwali_konto.deaktivierungen (
  konto_id uuid primary key references auth.users(id) on delete cascade,
  deaktiviert_am timestamptz not null,
  wiederherstellbar_bis timestamptz not null,
  check (wiederherstellbar_bis > deaktiviert_am)
);
alter table charwali_konto.registrierungsnachweise enable row level security;
alter table charwali_konto.deaktivierungen enable row level security;
revoke all on all tables in schema charwali_konto from public, anon, authenticated, service_role;

create function charwali_konto.aktuelle_bedingungen()
returns text language sql immutable
set search_path = pg_catalog, pg_temp
as $$ select '2026-12-13-v1'::text; $$;

create function charwali_konto.hat_bestaetigt(p_konto uuid)
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select exists (
    select from charwali_konto.registrierungsnachweise
    where konto_id=p_konto and bedingungen_version=charwali_konto.aktuelle_bedingungen()
  );
$$;

create function charwali_konto.bestaetigung_speichern(
  p_konto uuid, p_version text, p_volljaehrig boolean, p_akzeptiert boolean
)
returns void language plpgsql
set search_path = pg_catalog, pg_temp
as $$
begin
  if p_volljaehrig is distinct from true then
    raise exception using errcode='23514', message='Bitte bestätige, dass du mindestens 18 Jahre alt bist.';
  end if;
  if p_akzeptiert is distinct from true
    or p_version is distinct from charwali_konto.aktuelle_bedingungen() then
    raise exception using errcode='23514', message='Bitte akzeptiere die aktuelle Fassung der Nutzungsbedingungen.';
  end if;
  insert into charwali_konto.registrierungsnachweise(konto_id,bedingungen_version,volljaehrigkeit_bestaetigt)
    values (p_konto,p_version,true) on conflict (konto_id,bedingungen_version) do nothing;
end
$$;

create function charwali_konto.registrierung_protokollieren()
returns trigger language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare meta jsonb := new.raw_user_meta_data;
begin
  perform charwali_konto.bestaetigung_speichern(new.id,meta->>'nutzungsbedingungen_version',
    meta->'volljaehrigkeit_bestaetigt' = 'true'::jsonb,
    meta->'nutzungsbedingungen_akzeptiert' = 'true'::jsonb);
  return new;
end
$$;

create trigger charwali_konto_registrierung_protokollieren
after insert on auth.users for each row
execute function charwali_konto.registrierung_protokollieren();

create function charwali_konto.ist_aktiv()
returns boolean language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select charwali_konto.hat_bestaetigt(auth.uid()) and not exists (
    select from charwali_konto.deaktivierungen where konto_id=auth.uid()
  );
$$;

-- An API request takes a shared account lock. A lifecycle transition takes
-- the exclusive lock directly, without upgrading a shared lock.
create function public.charwali_konto_api_pruefen()
returns void language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  konto uuid := auth.uid();
  pfad text := current_setting('request.path',true);
  methode text := current_setting('request.method',true);
begin
  if konto is null then return; end if;
  if methode='POST' and pfad in ('/rpc/charwali_konto_status',
    '/rpc/charwali_konto_deaktivieren','/rpc/charwali_konto_wiederherstellen',
    '/rpc/charwali_konto_bestaetigen') then
    return;
  end if;
  perform pg_advisory_xact_lock_shared(hashtextextended(konto::text,215607031));
  if not charwali_konto.ist_aktiv() then
    raise exception using errcode='42501',
      message='Das Spielerkonto ist deaktiviert oder die aktuelle Bestätigung fehlt.';
  end if;
end
$$;

create function public.charwali_konto_status()
returns jsonb language sql stable security definer
set search_path = pg_catalog, pg_temp
as $$
  select jsonb_build_object(
    'spieler_name', p.spieler_name,
    'bedingungen_version', charwali_konto.aktuelle_bedingungen(),
    'bestaetigung_erforderlich', not charwali_konto.hat_bestaetigt(p.id),
    'deaktiviert', d.konto_id is not null,
    'wiederherstellbar_bis', d.wiederherstellbar_bis,
    'wiederherstellung_moeglich', coalesce(clock_timestamp() < d.wiederherstellbar_bis,false)
  )
  from public.charwali_profile p
  left join charwali_konto.deaktivierungen d on d.konto_id=p.id
  where p.id=auth.uid();
$$;

create function public.charwali_konto_bestaetigen(p_version text, p_volljaehrig boolean, p_akzeptiert boolean)
returns void language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare konto uuid := auth.uid();
begin
  if konto is null or not exists (select from public.charwali_profile where id=konto) then
    raise insufficient_privilege;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(konto::text,215607031));
  perform charwali_konto.bestaetigung_speichern(konto,p_version,p_volljaehrig,p_akzeptiert);
end
$$;

create function public.charwali_konto_deaktivieren()
returns timestamptz language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  konto uuid := auth.uid();
  zeit timestamptz;
  frist timestamptz;
begin
  if konto is null then raise insufficient_privilege; end if;
  perform pg_advisory_xact_lock(hashtextextended(konto::text,215607031));
  select wiederherstellbar_bis into frist
    from charwali_konto.deaktivierungen where konto_id=konto;
  if found then return frist; end if;
  if not exists (select from public.charwali_profile where id=konto) then
    raise exception 'Kein Spielerprofil vorhanden.';
  end if;
  if exists (select from public.charwali_sitzplaetze where spieler_id=konto)
    or exists (select from public.charwali_ersatzwarteliste where spieler_id=konto and status='wartet') then
    raise exception 'Verlasse zuerst den Spieltisch oder warte auf das Ende der Ersatzvermittlung.';
  end if;
  zeit := clock_timestamp();
  frist := zeit + interval '720 hours';
  insert into charwali_konto.deaktivierungen values (konto,zeit,frist);
  return frist;
end
$$;

create function public.charwali_konto_wiederherstellen()
returns boolean language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare konto uuid := auth.uid();
begin
  if konto is null then raise insufficient_privilege; end if;
  perform pg_advisory_xact_lock(hashtextextended(konto::text,215607031));
  delete from charwali_konto.deaktivierungen
    where konto_id=konto and clock_timestamp() < wiederherstellbar_bis;
  return found;
end
$$;

revoke all on all functions in schema charwali_konto from public, anon, authenticated, service_role;
grant execute on function charwali_konto.ist_aktiv() to authenticated;
revoke all on function public.charwali_konto_api_pruefen(), public.charwali_konto_status(),
  public.charwali_konto_deaktivieren(), public.charwali_konto_wiederherstellen(),
  public.charwali_konto_bestaetigen(text,boolean,boolean)
  from public, anon, authenticated, service_role;
grant execute on function public.charwali_konto_api_pruefen() to anon, authenticated, service_role;
grant execute on function public.charwali_konto_status(), public.charwali_konto_deaktivieren(),
  public.charwali_konto_wiederherstellen(), public.charwali_konto_bestaetigen(text,boolean,boolean) to authenticated;

-- Realtime does not call the PostgREST request hook.
do $$
declare tabelle text;
begin
  foreach tabelle in array array['charwali_spiele','charwali_sitzplaetze','charwali_tische',
    'charwali_profile','charwali_spieler_karten','spielstaende'] loop
    execute format('create policy charwali_konto_aktiv on public.%I as restrictive for all to authenticated
      using ((select charwali_konto.ist_aktiv())) with check ((select charwali_konto.ist_aktiv()))',tabelle);
  end loop;

  -- Conflicting hooks must be composed deliberately on the target.
  if exists (
    select from pg_db_role_setting s
    cross join lateral unnest(s.setconfig) as cfg(eintrag)
    where s.setrole in (0,'authenticator'::regrole)
      and s.setdatabase in (0,(select oid from pg_database where datname=current_database()))
      and split_part(cfg.eintrag,'=',1)='pgrst.db_pre_request'
  ) or coalesce(current_setting('pgrst.db_pre_request',true),'') <> '' then
    raise exception 'Ein vorhandener PostgREST-Request-Hook muss zuerst abgeglichen werden.';
  end if;
end
$$;

alter role authenticator set pgrst.db_pre_request = 'public.charwali_konto_api_pruefen';
notify pgrst, 'reload config';
notify pgrst, 'reload schema';
