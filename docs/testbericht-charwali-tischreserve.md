# CHARWALI · Testbericht zur Korrektur der Tischreserve

6. Dezember 2026 · Zweig `codex/charwali-tischfreigabe` · Ausgangscommit `1f66167`

| Prüfung | Ergebnis |
| --- | --- |
| Fehler mit der ursprünglichen Beschränkung | Mit `CHECK (((tisch_nummer >= 1) AND (tisch_nummer <= 5)))` und einer laufenden Partie am einzigen 5-Token-Tisch bricht die alte Migration beim Anlegen von Tisch 6 mit SQLSTATE `23514` und `charwali_tische_tisch_nummer_check` ab. Dieselbe Ausgangslage wurde mit der korrigierten Migration erfolgreich migriert. Tisch 6 hat vier freie Sitze und einen eigenen Spielzustand. Für jede Einsatzstufe steht danach ein freier Tisch zur Verfügung. |
| Positive und eindeutige Tischnummern | Werte größer als 5 sind zulässig. PostgreSQL wies 0 und −1 mit `23514`, NULL mit `23502` und eine doppelte Tischnummer mit `23505` zurück. Die Tests decken die Weiterverwendung eines vorhandenen eindeutigen Indexes und seine Anlage bei fehlender Eindeutigkeit ab. |
| Reserven je Einsatzstufe | Für 5, 10, 20, 50 und 100 Token erzeugten zwei Serien mit je 20 parallelen authentifizierten Beitritten jeweils genau einen zusätzlichen Tisch pro Stufe. Die vier Plätze je Tisch wurden je einmal belegt. Ein Konto erhielt bei konkurrierenden Beitritten insgesamt nur einen Sitz. |
| Deaktivierung und Reaktivierung | In jeder der fünf Stufen blendete der Worker nach 15 Minuten zusätzliche freie Tische aus. Inaktive Tische wiesen Beitritte zurück. Bei Belegung der letzten freien Reserve erschien der erste inaktive Tisch unter derselben UUID, Tischnummer und Gruppenkennung wieder in der Lobby. Die Gesamtzahl der gespeicherten Tische blieb konstant. Vor Ablauf der Frist blieb der Zusatzbestand aktiv. Der Worker übersprang einen gesperrten Tisch. Ein abgebrochener Beitritt ließ Sitz und Reserve unverändert. Zwei gleichzeitige Beitritte an verschiedenen Tischen derselben Stufe reaktivierten genau eine Reserve. |
| Konten, Guthaben, Gebühren und laufende Spiele | Der synthetische Ausgangsbestand umfasste 7 Konten mit 1.045 Token, darunter Saida mit 100 Token, sowie 56 Gebührenbuchungen über 87 Token. Zeilenvergleiche vor und nach der Migration bestätigten identische Auth-Konten, Profile, Spielstände, Gebührenbuchungen und vorhandene Spiel-, Sitz-, Karten- und Abschlussdaten. UUIDs, Nummern, Einsätze und Wartungsstatus der ursprünglichen Tische stimmten ebenfalls überein. Im zweiten Szenario ließ die Tischpflege laufendes Spiel, besetzte Sitze, Einladungen und Ersatzwarteliste unverändert. Die Einladung ließ sich anschließend einlösen. |
| Prüfung weiterer Tischgrenzen | In den versionierten SQL-Beschränkungen, Funktionen und Laufzeitkomponenten wurde eine weitere wirksame Fünf-Tische-Grenze in `charwali_administration(integer)` gefunden. Die korrigierte Migration ersetzt diese Funktion. Ein Test prüft die Buchung und Einnahmensumme für den bereits inaktiven Tisch 6. Die früheren Funktionsdefinitionen bleiben Teil der Migrationshistorie. Die aktive Lobby gruppiert dynamisch nach fünf Einsatzstufen und rendert sämtliche gelieferten Tische. Die Administrationsansicht rendert sämtliche gelieferten Tischzeilen. Die gezielte Wartung der Tische 1 und 2 und die Belegung mit vier Spielern sind unabhängig von der Anzahl verfügbarer Tische. |
| SQL-Regressionen und Lobbyabfragen | Die Datenbanktests für Veröffentlichung, Tischfunktionen, Gebührenabrechnung, Training und Aufdeckfristen bestanden. Bei 20 parallelen Lobbyabfragen mit 100 zusätzlichen aktiven und 1.000 inaktiven Tischen enthielten die Antworten ausschließlich aktive Tische. |
| Browser, Build und Lint | Chromium zeigte Tisch 1-B bei 320, 390, 844 und 1440 CSS-Pixeln ohne horizontales Abschneiden. Der Browsertest prüfte Auswahl, Ausblenden und Wiederanzeigen sowie Tisch 6 in der Gebührenübersicht. Der Produktionsbuild bestand mit der Vite-Warnung zur Chunkgröße. Oxlint meldete 69 Warnungen und keine Fehler. |

## Testumgebung und Wiederholung

Die Datenbanktests liefen mit PostgreSQL 16.16 auf dem Basisschema des Repositorys und allen Vorgängermigrationen. Beide Läufe setzen vor dem Upgrade ausdrücklich die ursprüngliche CHECK-Beschränkung. Der Test legt je Aufruf eine temporäre Datenbank an und entfernt sie anschließend. `pg` für Node.js muss auflösbar sein.

```sh
export CHARWALI_TEST_PG=postgresql://postgres@127.0.0.1:55440/postgres
node tests/tischreserve/datenbank.mjs --laufendes-spiel
node tests/tischreserve/datenbank.mjs
```

Der Worker wurde direkt aufgerufen. Zum Test der Frist wurden die Zeitstempel im Testbestand gesetzt. Der minutengenaue Lauf durch `pg_cron` wurde im Supabase-Zielsystem nicht geprüft. Die Browsertests verwendeten einen lokalen Produktionsbuild mit simulierten Supabase-HTTP-Antworten.

```sh
VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build
npm run preview -- --host 127.0.0.1
# In einem zweiten Terminal, mit verfügbarem playwright-core und Chromium
CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs
```

Die Bestandsprüfung verwendete ausschließlich synthetische Daten mit den angegebenen Eckwerten. Die persönliche lokale Supabase-Datenbank und die Online-Datenbank wurden nicht verwendet. Es gab keinen Merge mit `main` und kein Deployment.
