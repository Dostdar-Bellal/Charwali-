begin;

-- Die Reservierung hält Kapazität frei. Sie belegt keine Sitzzeile und
-- nimmt dadurch weder an Bereitschaft noch am Spielbeginn teil.
create table public.charwali_tischeinladungen (
  code uuid primary key default gen_random_uuid(),
  tisch_id uuid not null references public.charwali_tische(id) on delete cascade,
  erstellt_von uuid not null,
  offen integer not null check (offen between 0 and 3),
  endet_am timestamptz not null default (clock_timestamp() + interval '5 minutes')
);
create index charwali_einladung_tisch_frist on public.charwali_tischeinladungen (tisch_id, endet_am);
create table public.charwali_einladung_einloesungen (
  code uuid not null references public.charwali_tischeinladungen on delete cascade,
  spieler_id uuid not null,
  primary key (code, spieler_id)
);
alter table public.charwali_tischeinladungen enable row level security;
alter table public.charwali_einladung_einloesungen enable row level security;
revoke all on public.charwali_tischeinladungen, public.charwali_einladung_einloesungen
  from public, anon, authenticated, service_role;

create function public.charwali_tisch_reserviert(p_tisch_id uuid, p_zeit timestamptz)
returns integer language sql stable
set search_path = pg_catalog, public, pg_temp
as $$
  select coalesce(sum(e.offen), 0)::integer from public.charwali_tischeinladungen e
  where e.tisch_id = p_tisch_id and e.endet_am > p_zeit
$$;

create function public.charwali_tischbelegung()
returns table (tisch_id uuid, besetzt integer, reserviert integer)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select t.id, count(s.spieler_id)::integer, public.charwali_tisch_reserviert(t.id, statement_timestamp())
  from public.charwali_tische t left join public.charwali_sitzplaetze s on s.tisch_id=t.id
  where auth.uid() is not null group by t.id
$$;

create function public.charwali_tischeinladung_anzeigen(p_code uuid)
returns table (tisch_id uuid, tisch_nummer integer, einsatz integer, reserviert integer, endet_am timestamptz)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select t.id, t.tisch_nummer, t.einsatz, e.offen, e.endet_am
  from public.charwali_tischeinladungen e join public.charwali_tische t on t.id=e.tisch_id
  join public.charwali_sitzplaetze g on g.tisch_id=t.id and g.spieler_id=e.erstellt_von
  where auth.uid() is not null and e.code=p_code and e.endet_am > statement_timestamp() and not t.wartung
    and (e.offen > 0 or exists (select from public.charwali_sitzplaetze s
      where s.tisch_id = t.id and s.spieler_id = auth.uid()))
$$;

create function public.charwali_tischeinladung_erstellen(p_tisch_id uuid, p_plaetze integer)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  einladung public.charwali_tischeinladungen%rowtype;
  frei integer;
begin
  if auth.uid() is null or p_plaetze is null or p_plaetze not between 1 and 3 then
    raise exception 'Bitte melde dich an und wähle zwischen einem und drei Plätzen.';
  end if;
  perform 1 from public.charwali_tische where id=p_tisch_id and not wartung for update;
  if not found then raise exception 'Dieser Tisch ist nicht verfügbar.'; end if;
  perform public.charwali_tisch_bereinigen(p_tisch_id);
  if not exists (select from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id=auth.uid()) then
    raise exception 'Setze dich zuerst an diesen Tisch.';
  end if;
  if exists (select from public.charwali_spiele s where s.tisch_id=p_tisch_id
    and not public.charwali_tisch_freigebbar(s.phase,s.spielstatus)) then
    raise exception 'Einladungen sind zwischen den Händen möglich.';
  end if;
  delete from public.charwali_tischeinladungen where tisch_id=p_tisch_id and
    (endet_am <= clock_timestamp() or (erstellt_von=auth.uid() and offen>0));
  select count(*) into frei from public.charwali_sitzplaetze where tisch_id=p_tisch_id and spieler_id is null;
  if p_plaetze > frei - public.charwali_tisch_reserviert(p_tisch_id,clock_timestamp()) then
    raise exception 'Für diese Einladung gibt es nicht genug freie Plätze.';
  end if;
  insert into public.charwali_tischeinladungen (tisch_id, erstellt_von, offen)
  values (p_tisch_id, auth.uid(), p_plaetze) returning * into einladung;
  return jsonb_build_object('code',einladung.code,'endet_am',einladung.endet_am,'reserviert',einladung.offen);
end
$$;

alter function public.charwali_tisch_beitreten(integer) rename to charwali_tisch_beitreten_ohne_reservierung;
revoke all on function public.charwali_tisch_beitreten_ohne_reservierung(integer)
  from public, anon, authenticated, service_role;

create function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table(tisch_id uuid, tisch_nummer integer, platz_nummer integer, spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  ziel uuid;
  frei integer;
begin
  if auth.uid() is null then raise insufficient_privilege using message = 'Bitte zuerst anmelden.'; end if;
  select t.id into ziel from public.charwali_tische t where t.tisch_nummer=p_tisch_nummer for update;
  if not found then raise exception 'Tisch nicht gefunden.'; end if;
  perform public.charwali_tisch_bereinigen(ziel);
  if not exists (select from public.charwali_sitzplaetze s where s.tisch_id=ziel and s.spieler_id=auth.uid()) then
    select count(*) into frei from public.charwali_sitzplaetze s where s.tisch_id=ziel and s.spieler_id is null;
    if frei > 0 and frei <= public.charwali_tisch_reserviert(ziel,clock_timestamp()) then
      raise exception 'Die freien Plätze sind momentan für Einladungen reserviert.';
    end if;
  end if;
  return query select * from public.charwali_tisch_beitreten_ohne_reservierung(p_tisch_nummer);
end
$$;

create function public.charwali_tischeinladung_beitreten(p_code uuid)
returns table(tisch_id uuid, tisch_nummer integer, platz_nummer integer, spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  einladung public.charwali_tischeinladungen%rowtype;
  nummer integer;
begin
  if auth.uid() is null then raise insufficient_privilege using message = 'Bitte zuerst anmelden.'; end if;
  select t.tisch_nummer into nummer from public.charwali_tische t
    join public.charwali_tischeinladungen e on e.tisch_id=t.id
    where e.code=p_code and not t.wartung for update of t;
  if not found then raise exception 'Die Einladung ist ungültig oder der Tisch ist nicht verfügbar.'; end if;
  perform public.charwali_tisch_bereinigen((select t.id from public.charwali_tische t where t.tisch_nummer=nummer));
  select * into einladung from public.charwali_tischeinladungen where code=p_code for update;
  if not found or einladung.endet_am <= clock_timestamp() or not exists (
    select from public.charwali_sitzplaetze s where s.tisch_id=einladung.tisch_id and s.spieler_id=einladung.erstellt_von
  ) then raise exception 'Die Einladung ist nicht mehr gültig.'; end if;
  if not exists (select from public.charwali_sitzplaetze s
    where s.tisch_id=einladung.tisch_id and s.spieler_id=auth.uid()) then
    if einladung.offen <= 0 then raise exception 'Alle reservierten Plätze wurden bereits belegt.'; end if;
    insert into public.charwali_einladung_einloesungen(code,spieler_id) values (p_code,auth.uid())
      on conflict do nothing;
    if not found then raise exception 'Du hast diese Einladung bereits eingelöst.'; end if;
    update public.charwali_tischeinladungen set offen=offen-1 where code=p_code;
  end if;
  return query select * from public.charwali_tisch_beitreten_ohne_reservierung(nummer);
end
$$;

-- Ein Gastgeber, der den Tisch verlässt, kann dort keine Plätze blockieren.
create function public.charwali_einladungen_freigeben()
returns trigger language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if old.spieler_id is not null and new.spieler_id is distinct from old.spieler_id then
    delete from public.charwali_tischeinladungen where tisch_id=old.tisch_id and erstellt_von=old.spieler_id;
  end if;
  return new;
end
$$;

create trigger charwali_einladungen_freigeben
after update of spieler_id on public.charwali_sitzplaetze
for each row execute function public.charwali_einladungen_freigeben();

revoke all on function public.charwali_tisch_reserviert(uuid,timestamptz),
  public.charwali_einladungen_freigeben() from public, anon, authenticated, service_role;
revoke all on function public.charwali_tischbelegung(), public.charwali_tischeinladung_anzeigen(uuid),
  public.charwali_tischeinladung_erstellen(uuid,integer), public.charwali_tischeinladung_beitreten(uuid),
  public.charwali_tisch_beitreten(integer) from public, anon;
grant execute on function public.charwali_tischbelegung(), public.charwali_tischeinladung_anzeigen(uuid),
  public.charwali_tischeinladung_erstellen(uuid,integer), public.charwali_tischeinladung_beitreten(uuid),
  public.charwali_tisch_beitreten(integer) to authenticated;
notify pgrst, 'reload schema';

commit;
