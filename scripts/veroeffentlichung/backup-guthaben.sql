set local timezone = 'UTC';
set local datestyle = 'ISO, YMD';
set local row_security = off;
with bestand as (
  select encode(sha256(convert_to(jsonb_agg(to_jsonb(s) order by s.id)::text,'UTF8')),'hex') as digest
  from public.spielstaende s
)
select coalesce(digest = 'GUTHABEN_SHA256', false) as charwali_bestand_identisch from bestand \gset
\if :charwali_bestand_identisch
  \echo Vollstaendige Guthabendatensaetze stimmen mit der wiederhergestellten Sicherung ueberein.
\else
  do $$begin raise exception 'Online-Guthabensatz weicht von der wiederhergestellten Sicherung ab.'; end$$;
\endif
