begin;

alter table public.charwali_profile add column profilfoto text
  check (octet_length(profilfoto) <= 100000
    and profilfoto ~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$');

create function public.charwali_profilfoto_speichern(p_foto text)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then raise insufficient_privilege using message='Bitte zuerst anmelden.'; end if;
  update public.charwali_profile set profilfoto=p_foto where id=auth.uid();
  if not found then raise exception 'Das Spielerprofil wurde nicht gefunden.'; end if;
end
$$;

drop function public.charwali_tischlaender(uuid);
create function public.charwali_tischlaender(p_tisch_id uuid)
returns table (spieler_id uuid, land_code text, profilfoto text)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select s.spieler_id, p.land_code, p.profilfoto
  from public.charwali_sitzplaetze s
  join public.charwali_profile p on p.id=s.spieler_id
  where auth.uid() is not null and s.tisch_id=p_tisch_id
$$;

revoke all on function public.charwali_profilfoto_speichern(text), public.charwali_tischlaender(uuid) from public, anon;
grant execute on function public.charwali_profilfoto_speichern(text), public.charwali_tischlaender(uuid) to authenticated;
notify pgrst, 'reload schema';
commit;
