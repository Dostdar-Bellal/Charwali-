# Charwali · Freigabe und Browsertest der fünf Tische

## Lokale Installation

Die Datenmigration liegt in `supabase/wartung/202612030004_tische_1_und_2_freigeben.sql`.
Sie wird nach Migration `202612030003` einmalig mit einem Datenbank-Admin
ausgeführt. Vor dem Ausführen in derselben Datenbanksitzung die unabhängig
bestätigte UUID des früheren Kartengebers setzen. Die UUID bleibt lokal.

```sql
select set_config('charwali.freigabe_altgeber_id', '<lokal bestätigte UUID>', false);
```

Die Migration verlangt zwei Wartungstische mit den erwarteten Einsätzen
und Phasen, je vier freien Sitzen, leeren privaten Kartenbeständen und
alten Kartenziehungen. Sie bricht bei einem Topf- oder Buchungsmerkmal,
weiteren ungeklärten Spielfeldern und laufender Sortierung ab. Für den Rundenindex sind
SQL-NULL und 0 zulässig. Bei einem Prüfungsfehler bleiben die vorhandenen Wartungssperren bestehen. Nach erfolgreicher Anwendung enthält
`charwali_tisch_altstandsarchiv` je Tisch die vollständigen ursprünglichen
Tisch-, Sitz- und Spielzeilen. Die Anwendungsrollen haben keinen Zugriff
auf das Archiv.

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
an Tisch 1 und 2 mit einem synthetischen Geberprofil eingerichtet.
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

In der isolierten PostgreSQL-Datenbank führte ein offener Topf an Tisch 2
zum vollständigen Rollback. Beide Wartungssperren blieben bestehen, beide
Spielstände behielten ihre Phase und es entstand kein Archiveintrag. Der
Aufruf ohne bestätigte Geber-ID und die Wiederholung nach erfolgreicher
Freigabe wurden abgewiesen.

Der erfolgreiche Lauf archivierte beide alten Zustände, setzte beide
Tische auf `bereit` mit leerem Topf und machte alle fünf Tische in der
Lobby auswählbar. Eine getrennte Prüfung mit dem gleichen SQL in PGlite
verglich die archivierten Spielzeilen mit den Originalen und bestätigte
den Abbruch bei belegtem Sitz oder vorhandenem privatem Kartendatensatz.
Das vorhandene synthetische Guthaben blieb erhalten.

## Browserergebnis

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
