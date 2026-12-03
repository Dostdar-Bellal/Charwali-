-- Nur für die isolierte Browsertest-Datenbank. Jeder Sitz erhält eine
-- Karte pro Rang, damit alle vier regulären Runden gespielt werden.
create function public.charwali_test_standardkarten()
returns trigger language plpgsql as $$
begin
  select jsonb_agg(karte order by n) into new.karten
  from (
    select k as karte, row_number() over (order by (k->>'rang')::int, k->>'farbe') as n
    from public.charwali_deck() k
  ) deck
  where ((n-1)%4)+1 = (
    select platz_nummer from public.charwali_sitzplaetze
    where tisch_id=new.tisch_id and spieler_id=new.spieler_id
  );
  return new;
end
$$;

create trigger charwali_test_standardkarten
before insert on public.charwali_spieler_karten
for each row execute function public.charwali_test_standardkarten();
