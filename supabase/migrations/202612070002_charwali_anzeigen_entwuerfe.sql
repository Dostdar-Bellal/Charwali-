begin;

-- Auch bestehende aktive Einträge bleiben unveröffentlicht. Ihre Daten bleiben erhalten.
create or replace view public.charwali_lobby_anzeigen with (security_invoker = true) as
  select id, partner, medienart, medien_url, ziel_url, beginn, ende
  from public.charwali_anzeigen
  where false;

-- Altbestand stehen lassen, neue und geänderte Anzeigen bleiben Entwürfe.
alter table public.charwali_anzeigen
  add constraint charwali_anzeigen_nur_entwuerfe check (not aktiv) not valid;

drop policy charwali_anzeigen_lesen on public.charwali_anzeigen;
drop policy charwali_anzeigen_anlegen on public.charwali_anzeigen;
drop policy charwali_anzeigen_aendern on public.charwali_anzeigen;

create function public.charwali_anzeigen_admin()
returns setof public.charwali_anzeigen
language plpgsql stable security definer
set search_path = pg_catalog, pg_temp
as $$
begin
  if public.charwali_ist_administrator() is not true then
    raise insufficient_privilege using message = 'Administratorberechtigung erforderlich.';
  end if;
  return query select a.* from public.charwali_anzeigen a order by a.beginn desc, a.id;
end;
$$;

create function public.charwali_anzeigen_entwurf_speichern(
  p_id uuid, p_partner text, p_medienart text, p_medien_url text,
  p_ziel_url text, p_beginn timestamptz, p_ende timestamptz
)
returns setof public.charwali_anzeigen
language plpgsql security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  entwurf public.charwali_anzeigen;
begin
  if public.charwali_ist_administrator() is not true then
    raise insufficient_privilege using message = 'Administratorberechtigung erforderlich.';
  end if;

  if p_id is null then
    insert into public.charwali_anzeigen (partner, medienart, medien_url, ziel_url, beginn, ende, aktiv)
    values (btrim(p_partner), p_medienart, p_medien_url, p_ziel_url, p_beginn, p_ende, false)
    returning * into entwurf;
  else
    update public.charwali_anzeigen set
      partner = btrim(p_partner),
      medienart = p_medienart,
      medien_url = p_medien_url,
      ziel_url = p_ziel_url,
      beginn = p_beginn,
      ende = p_ende,
      aktiv = false
    where id = p_id
    returning * into entwurf;

    if not found then
      raise no_data_found using message = 'Anzeige wurde nicht gefunden.';
    end if;
  end if;
  return next entwurf;
end;
$$;

revoke all on function public.charwali_anzeigen_admin(),
  public.charwali_anzeigen_entwurf_speichern(uuid, text, text, text, text, timestamptz, timestamptz)
  from public, anon, authenticated, service_role;
grant execute on function public.charwali_anzeigen_admin(),
  public.charwali_anzeigen_entwurf_speichern(uuid, text, text, text, text, timestamptz, timestamptz)
  to authenticated;

commit;
