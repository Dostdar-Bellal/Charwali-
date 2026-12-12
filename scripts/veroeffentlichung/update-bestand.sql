do $bestand$
begin
  if encode(sha256(convert_to(concat_ws('|',
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from auth.users t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.spielstaende t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_profile t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spiele t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_tische t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_sitzplaetze t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spieler_karten t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_ersatzwarteliste t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_spielabschluesse t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_gebuehrenbuchungen t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingsraeume t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingssitze t) q),
    (select coalesce(string_agg(h,',' order by h),'') from (select encode(sha256(convert_to(jsonb_build_array(t.xmin::text,to_jsonb(t))::text,'UTF8')),'hex') h from public.charwali_trainingsgewinne t) q)),'UTF8')),'hex') is distinct from 'SPIEL_SHA256' then
    raise exception 'Spiel- oder Kontodaten seit Wartungsbeginn veraendert. Update gestoppt.';
  end if;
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
