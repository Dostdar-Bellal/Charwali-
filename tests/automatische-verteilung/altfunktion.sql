-- Nachbildung des installierten Vertrags anhand des Windows-Fehlers.
-- Ein eingebuchter Geber darf manuell austeilen, eine Sitzung ohne UID nicht.
create or replace function public.charwali_karten_austeilen(p_id uuid,p_hands jsonb)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then raise exception 'Nicht angemeldet.'; end if;
  if not exists (
    select from public.charwali_spiele g join public.charwali_sitzplaetze s on s.tisch_id=g.tisch_id
    where g.tisch_id=p_id and g.phase='neuerGeber' and s.spieler_id=auth.uid() and g.kartengeber_id=auth.uid()
  ) then
    raise insufficient_privilege using message='Nur der Kartengeber darf die Karten verteilen.';
  end if;
  insert into public.charwali_spieler_karten(tisch_id,spieler_id,karten,sortieren_fertig,aktualisiert_am)
    select p_id,h.spieler_id,h.karten,false,clock_timestamp()
    from jsonb_to_recordset(p_hands) as h(spieler_id uuid,karten jsonb);
end
$$;
