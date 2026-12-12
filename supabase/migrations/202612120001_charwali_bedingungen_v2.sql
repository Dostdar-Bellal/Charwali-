begin;
do $$
begin
  if charwali_konto.aktuelle_bedingungen() is distinct from '2026-12-13-v1' then
    raise exception 'Unerwartete Ausgangsversion der Nutzungsbedingungen';
  end if;
end $$;

-- Existing evidence remains tied to v1. No consent is inferred for v2.
create or replace function charwali_konto.aktuelle_bedingungen()
returns text language sql immutable
set search_path = pg_catalog, pg_temp
as $$ select '2026-12-13-v2'::text; $$;
commit;
