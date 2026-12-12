do $bestand$
begin
  if not exists (select from (
select
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.spielstaende s) as guthaben,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(u) order by u.id), '[]'::jsonb)::text,'UTF8')),'hex') from auth.users u) as konten,
  (select encode(sha256(convert_to(coalesce(jsonb_agg(to_jsonb(p) order by p.id), '[]'::jsonb)::text,'UTF8')),'hex') from public.charwali_profile p) as profile
  ) v where guthaben='GUTHABEN_SHA256' and konten='KONTEN_SHA256' and profile='PROFILE_SHA256') then
    raise exception 'Guthaben, Konten oder Profile seit der Vorpruefung veraendert.';
  end if;
end
$bestand$;
