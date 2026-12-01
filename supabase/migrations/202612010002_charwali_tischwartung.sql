begin;

alter table public.charwali_tische
  add column wartung boolean not null default false;

update public.charwali_tische set wartung = true where tisch_nummer in (1, 2);
revoke insert, update, delete, truncate on public.charwali_tische
  from public, anon, authenticated;

-- Die bestehenden RPC-Implementierungen bleiben intern erhalten.
alter function public.charwali_tisch_beitreten(integer)
  rename to charwali_tisch_beitreten_intern;
alter function public.charwali_spiel_aktion(uuid,bigint,text,jsonb)
  rename to charwali_spiel_aktion_intern;

revoke execute on function public.charwali_tisch_beitreten_intern(integer),
  public.charwali_spiel_aktion_intern(uuid,bigint,text,jsonb)
  from public, anon, authenticated, service_role;

create function public.charwali_tisch_beitreten(p_tisch_nummer integer)
returns table(tisch_id uuid, tisch_nummer integer, platz_nummer integer, spieler_name text)
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  gesperrt boolean;
begin
  if auth.uid() is null then raise exception 'Bitte zuerst anmelden.'; end if;
  select t.wartung into gesperrt from public.charwali_tische t
    where t.tisch_nummer=p_tisch_nummer for update;
  if gesperrt then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;
  return query select * from public.charwali_tisch_beitreten_intern(p_tisch_nummer);
end
$$;

create function public.charwali_spiel_aktion(
  p_tisch_id uuid, p_revision bigint, p_aktion text, p_argumente jsonb
)
returns jsonb
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  gesperrt boolean;
begin
  if auth.uid() is null then raise exception 'Bitte zuerst anmelden.'; end if;
  select t.wartung into gesperrt from public.charwali_tische t where t.id=p_tisch_id for update;
  if gesperrt then raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten'; end if;
  return public.charwali_spiel_aktion_intern(p_tisch_id,p_revision,p_aktion,p_argumente);
end
$$;

revoke execute on function public.charwali_tisch_beitreten(integer),
  public.charwali_spiel_aktion(uuid,bigint,text,jsonb) from public, anon;
grant execute on function public.charwali_tisch_beitreten(integer),
  public.charwali_spiel_aktion(uuid,bigint,text,jsonb) to authenticated;

create function public.charwali_bereitschaft_waehrend_wartung_sperren()
returns trigger language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if current_user = 'authenticated' and old.bereit is distinct from new.bereit
     and exists (select 1 from public.charwali_tische t where t.id=old.tisch_id and t.wartung) then
    raise exception 'Vorübergehend nicht verfügbar – Wartungsarbeiten';
  end if;
  return new;
end
$$;

create trigger charwali_bereitschaft_waehrend_wartung_sperren
before update of bereit on public.charwali_sitzplaetze
for each row execute function public.charwali_bereitschaft_waehrend_wartung_sperren();

create or replace function public."charwali_sitzplaetze_aufräumen"()
returns integer
language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  anzahl integer;
begin
  with freie_sitze as (
    select platz.id
    from public.charwali_sitzplaetze platz
    where platz.spieler_id is not null
      and not exists (select 1 from public.charwali_tische t where t.id=platz.tisch_id and t.wartung)
      and (platz.zuletzt_aktiv is null or platz.zuletzt_aktiv < now() - interval '90 seconds')
      and not exists (
        select 1 from public.charwali_spiele s where s.tisch_id=platz.tisch_id
          and s.spielstatus ? 'handId'
          and s.phase in ('bereit','neuerGeber','verteilen','runde')
      )
    order by platz.tisch_id, platz.platz_nummer
    for update of platz skip locked
  )
  update public.charwali_sitzplaetze platz
  set spieler_id=null, spieler_name=null, status='frei', bereit=false, zuletzt_aktiv=null
  from freie_sitze
  where platz.id=freie_sitze.id;
  get diagnostics anzahl = row_count;
  return anzahl;
end
$$;

notify pgrst, 'reload schema';

commit;
