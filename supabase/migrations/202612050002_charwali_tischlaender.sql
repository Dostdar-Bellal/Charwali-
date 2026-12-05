begin;

-- Die Sitzabfrage liefert nur das gewählte Land bereits sichtbarer Spieler.
-- Der Länderwert bleibt im Profil und muss nicht in Sitzzeilen kopiert werden.
create function public.charwali_tischlaender(p_tisch_id uuid)
returns table (spieler_id uuid, land_code text)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select s.spieler_id, p.land_code
  from public.charwali_sitzplaetze s
  join public.charwali_profile p on p.id = s.spieler_id
  where auth.uid() is not null and s.tisch_id = p_tisch_id
$$;

revoke all on function public.charwali_tischlaender(uuid) from public, anon;
grant execute on function public.charwali_tischlaender(uuid) to authenticated;
notify pgrst, 'reload schema';

commit;
