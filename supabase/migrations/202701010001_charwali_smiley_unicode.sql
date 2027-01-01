begin;

-- Keep the deployed function (including its checks and rate limits) intact.
-- Only repair its seven-member allowlist; use ASCII code points to avoid
-- editor/SQL-clipboard encoding faults. Abort if the expected clause differs.
do $migration$
declare
  definition text := pg_get_functiondef('public.charwali_tischkommunikation_senden(uuid,text,text)'::regprocedure);
  clause text := $pattern$if[[:space:]]+p_art[[:space:]]*=[[:space:]]*'smiley'[[:space:]]+and[[:space:]]+nachricht[[:space:]]+not[[:space:]]+in[[:space:]]*\([^)]*\)[[:space:]]+then$pattern$;
  matches integer;
begin
  select count(*) into matches from regexp_matches(definition, clause, 'gi');
  if matches <> 1 then
    raise exception 'Smiley-Pruefung weicht vom erwarteten Stand ab; Migration abgebrochen.';
  end if;
  execute regexp_replace(definition, clause,
    $replacement$if p_art='smiley' and nachricht not in (pg_catalog.chr(128522),pg_catalog.chr(128514),pg_catalog.chr(128077),pg_catalog.chr(128079),pg_catalog.chr(10084)||pg_catalog.chr(65039),pg_catalog.chr(128558),pg_catalog.chr(128546)) then$replacement$, 'i');
end
$migration$;

notify pgrst, 'reload schema';
commit;
