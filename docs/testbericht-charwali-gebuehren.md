# Testbericht · Charwali-Spielgebühr

## Testumgebung

Vier getrennte Chromium-Browserkontexte mit jeweils eigenem Supabase-Konto
und separatem Browser-Speicher. Lokale Dienste mit PostgreSQL 16.16,
GoTrue v2.177.0, PostgREST v12.2.12 und Supabase Realtime v2.34.47.
Der vollständige Ablauf bestand einmal per Polling und erneut mit aktivem
Realtime-Kanal. Alle vier Sitzungen empfingen im zweiten Lauf echte
Datenbankänderungen. Ausschließlich synthetische Spieler, Karten und
Guthaben. Das im Repository fehlende Charwali-Basisschema wurde durch
`tests/gebuehren/basisschema.sql` nachgebildet. Darauf liefen die sechs
versionierten Migrationen. Die Buchungs- und Auszahlungslogik der
Migrationen wurde im laufenden Spiel ausgeführt.

## Prüfablauf

An Tisch 3 traten vier Spieler mit jeweils 100 Token ein und setzten
20 Token pro Hand. Der zuerst eingetretene Spieler zog für alle. Die
Spieler verteilten die Karten, sortierten ihre Packs in der Oberfläche
und deckten sie in der vom Server festgelegten Reihenfolge auf.
Die Browser prüften Gewinneranzeige, Kartengeber, Brutto, Gebühr und
Netto. Nach der vierten Runde stimmten die drei anderen Spieler einzeln
der Fortsetzung zu. Der Rundensieger bestätigte als neuer Kartengeber.
Für die zweite Hand erhielt Sitz 1 über eine Testregel gezielt einen
Vierling. Der Test prüfte alle 52 Karten auf eindeutige IDs. Austeilen,
Sortieren, Aufdecken und Abrechnen liefen auch in dieser Hand über den
Client und die Spiel-RPCs.

## Geldfluss

Alle Zahlen in Token. Die Summe ist die Summe aller vier Guthaben, des
offenen Topfs und der separat einbehaltenen Gebühren.

| Prüfpunkt | Guthaben | Offener Topf | Gebührenbestand | Summe |
| --- | ---: | ---: | ---: | ---: |
| Vor dem Spiel | 400 | 0 | 0 | 400 |
| Erste Einsätze gebucht | 320 | 80 | 0 | 400 |
| Nach Runde 1 | 339 | 60 | 1 | 400 |
| Nach Runde 2 | 358 | 40 | 2 | 400 |
| Nach Runde 3 | 377 | 20 | 3 | 400 |
| Nach Runde 4 | 396 | 0 | 4 | 400 |
| Zweite Einsätze gebucht | 316 | 80 | 4 | 400 |
| Nach dem Vierling | 392 | 0 | 8 | 400 |

Je regulärer Runde wurden 20 brutto, 1 Gebühr und 19 netto gebucht.
Der Vierling ergab 80 brutto, 4 Gebühr und 76 netto. Das Journal enthielt
fünf eindeutige Buchungsbelege. Das angezeigte Endguthaben stimmte in
jedem Browser mit dem jeweiligen Datenbankguthaben überein.

## Zusätzliche Prüfungen

- Vier reguläre Gewinne zu je 5 Token ergaben zusammen 1 Token Gebühr.
- Eine doppelt eingereichte Buchung und eine Überzahlung veränderten weder
  Guthaben noch das Buchungsjournal.
- Eine vor der Migration gestartete Hand erhielt den vollen Bruttobetrag.
- Andere Felder im Guthabensatz blieben beim Buchen erhalten. Angemeldete
  Browserrollen können das Gebührenjournal und die interne Buchungsfunktion
  nicht direkt ändern beziehungsweise aufrufen.
- Produktionsbuild, Lint der geänderten React-Komponente und SQL-Prüfungen
  waren erfolgreich.

## Wiederholung

Die SQL-Prüfung steht in `tests/gebuehren/abrechnung.sql`. Sie nutzt eine
Transaktion mit anschließendem Rollback. Der Browserablauf steht in
`tests/gebuehren/vier-browser.mjs` und benötigt Chromium sowie
`playwright-core`. Der Test erwartet eine leere lokale Supabase-Testumgebung
mit dem Basisschema, allen sechs Migrationen und Tisch 3 mit vier freien
Sitzen und 20 Token Einsatz.

Für den Browserlauf werden `CHARWALI_TEST_API` und `CHARWALI_TEST_APP` als
Loopback-URLs, `CHARWALI_TEST_SERVICE_KEY` als lokaler Auth-Admin-Schlüssel
und `CHARWALI_TEST_DB_CONTAINER` als lokaler PostgreSQL-Container gesetzt.
`CHARWALI_TEST_CHROMIUM` überschreibt bei Bedarf den Chromium-Pfad.
Mit `CHARWALI_TEST_REALTIME=1` prüft der Lauf zusätzlich den Empfang echter
Realtime-Datenbankereignisse in allen vier Sitzungen.

Die [Migrationsreihenfolge](supabase-multiplayer.md#migrationsreihenfolge)
gilt für Datenbanken mit dem vorausgesetzten Charwali-Basisschema.
