# Charwali · Freigabe und Browsertest der fünf Tische

## Lokale Installation

Die Datenmigration liegt in `supabase/wartung/202612030004_tische_1_und_2_freigeben.sql`.
Sie wird nach Migration `202612030003` einmalig mit einem Datenbank-Admin
ausgeführt. Tisch 1 muss in Phase `neuerGeber` und Tisch 2 in Phase
`runde` sein. Bei beiden muss `kartengeber_id` SQL-NULL sein. Im JSON
werden `kartengeber: "Makay"`, genau vier alte Ziehungen und
`gleichstandSpieler: []` erwartet.

Die folgende Abfrage prüft die Kartenbestände für beide Tische in der
lokal wiederhergestellten Datenbank.

```sql
select t.tisch_nummer,
       (select count(*) from public.charwali_spieler_karten k where k.tisch_id=t.id) as spieler_karten,
       (select count(*)
        from public.charwali_private_karten k
        join public.charwali_spiele s on s.id=k.spiel_id
        where s.tisch_id=t.id) as private_karten
from public.charwali_tische t
where t.tisch_nummer in (1, 2)
order by t.tisch_nummer;
```

Die Migration verlangt zwei Wartungstische mit den erwarteten Einsätzen,
je vier freien Sitzen und jeweils null Kartenzeilen in beiden Tabellen.
Sie prüft die Kartenbestände unter Sperre erneut. Fehlende Tabellen,
vorhandene Kartenzeilen, Topf- oder Buchungsmerkmale, weitere ungeklärte
Spielfelder und laufende Sortierung führen zum Abbruch. Für den
Rundenindex sind SQL-NULL und 0 zulässig.

Vor dem Reset sichert `charwali_tisch_altstandsarchiv` für beide Tische
die vollständigen ursprünglichen Tisch-, Sitz- und Spielzeilen sowie die
beiden bestätigten leeren Kartenbestände. Die Anwendungsrollen haben
keinen Zugriff auf das Archiv.

Die historischen Einsatzbuchungen sind ungeklärt, da Topf und Einsatzbuchung
im erwarteten Altstand fehlen. Die Migration ändert weder Konten noch
Guthaben und erzeugt keine Abbuchungen, Erstattungen oder Gebührenbuchungen.

## Testumgebung und Wiederholung

Chromium 156, PostgreSQL 16.16, GoTrue 2.177.0 und PostgREST 12.2.12.
Die Vite-Produktionsversion lief lokal. Der Datenbankaufbau verwendet
das synthetische Basisschema aus `tests/gebuehren/basisschema.sql` und
die sieben bisherigen Migrationen. Der Client synchronisierte die
Spielfortschritte per Polling. Beim ersten Gesamtlauf verpasste die
Browserprüfung eine kurz sichtbare Rundenauswertung an Tisch 3. Im
Wiederholungslauf erfasste der Test die Ergebnisse direkt bei
DOM-Änderungen.

Für den Browsertest muss die isolierte Testdatenbank alle fünf Tische mit
je vier freien Sitzen, keine Spielerguthaben und keine Gebührenbelege
enthalten. Für die Migrationsprüfung werden die erwarteten Altstände
an Tisch 1 und 2 mit SQL-NULL als Geber-ID und `Makay` im JSON eingerichtet.
Nach der Freigabe erzwingt `tests/gebuehren/standardkarten.sql` für den
Test eine Verteilung ohne Vierling, damit an jedem Tisch alle vier
regulären Runden geprüft werden. Der Trigger gehört nur in die isolierte
Testdatenbank.

`node tests/gebuehren/fuenf-tische-browser.mjs` benötigt `playwright-core`
und Chromium. `CHARWALI_TEST_API` und `CHARWALI_TEST_APP` verweisen auf
lokale URLs mit `127.0.0.1`. `CHARWALI_TEST_SERVICE_KEY` enthält den
lokalen Auth-Admin-Schlüssel und `CHARWALI_TEST_DB_CONTAINER` den
lokalen PostgreSQL-Container. Optional kann der Chromium-Pfad über
`CHARWALI_TEST_CHROMIUM` gesetzt werden. Der Test erzeugt alle Anmeldedaten
zur Laufzeit und verwendet getrennte Browserkontexte.

## Migrationsprüfung

Die korrigierte Freigabe wurde in PGlite mit dem synthetischen
Basisschema, allen sieben Vorgängermigrationen und einer zusätzlichen
Testtabelle für `charwali_private_karten` mit den sechs gemeldeten Spalten
und dem Fremdschlüssel `spiel_id → charwali_spiele(id)` geprüft. Ein
privater Kartensatz an Tisch 3 wurde bei der Prüfung der Tische 1 und 2
korrekt ausgeklammert und blieb erhalten. Die lokale
Wiederherstellung war in dieser Umgebung nicht verfügbar.

Der Test verglich die vollständigen archivierten Zeilen mit den
Originalen und prüfte den Reset beider Tische. Die übrigen Tische
sowie die vorhandenen synthetischen Konten, Guthaben und Gebührenbelege
blieben unverändert. Ein offener Topf, falsche Geberdaten, ein fehlendes
Gleichstandsfeld, eine abweichende Ziehungsanzahl, ein belegter Sitz und
Kartenzeilen in jeweils einer der beiden Kartentabellen wurden einzeln
an Tisch 2 getestet. In jedem Fall blieben die Daten beider Tische
unverändert und es entstand kein Archiv. Ein Revisionsüberlauf beim
Reset rollte auch die bereits geschriebenen Archiveinträge zurück. Eine
fehlende Kartentabelle und der erneute Aufruf nach Freigabe führten
ebenfalls zum Abbruch.

## Browserergebnis des vorherigen Testlaufs

Der vollständige Lauf bestand an allen fünf Tischen mit insgesamt
20 getrennten Chromium-Kontexten. An jedem Tisch durchliefen vier Spieler
Anmeldung, Tischbeitritt, Bereitschaft, Geberziehung, Austeilen,
Sortieren, Aufdecken und Abrechnung. Alle vier Browser zeigten pro Runde
den richtigen Gewinner und Nettogewinn. Die angezeigten Endguthaben
stimmten mit der Datenbank überein.

| Tisch | Einsatz | Bruttotopf | Gebühr | Netto gesamt | Abgerechnete Runden |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 5 | 20 | 1 | 19 | 4 |
| 2 | 10 | 40 | 2 | 38 | 4 |
| 3 | 20 | 80 | 4 | 76 | 4 |
| 4 | 50 | 200 | 10 | 190 | 4 |
| 5 | 100 | 400 | 20 | 380 | 4 |

Tisch 1 und 2 sowie Tisch 3 und 4 liefen jeweils gleichzeitig mit acht
verschiedenen Spielern. Der Test bestätigte für beide Paare zwei
gleichzeitig gebuchte, getrennte Töpfe und glich nach jeder Auszahlung
Guthaben, offenen Topf und Gebühren für jeden Tisch einzeln ab. Eine
zusätzliche SQL-Prüfung mit der Rolle `authenticated` bestätigte, dass
ein Testspieler nur seine eigene private Kartenzeile lesen konnte.

Der separate bestehende Vier-Browser-Regressionstest an Tisch 3 war
erfolgreich. Er prüfte den Spielerwechsel, die Guthabensperre, die
Fortsetzung nach Einzelzustimmungen und eine weitere Hand mit Vierling.
Auch die SQL-Abrechnungsprüfung und der Vite-Produktionsbuild waren
erfolgreich. Es wurde ausschließlich mit synthetischen Konten und
Spielständen getestet.
