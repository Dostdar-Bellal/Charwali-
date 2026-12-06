# Testbericht zu Startguthaben und Ersatzbereitschaft

- **Datum** 6. Dezember 2026
- **Entwicklungszweig** `codex/charwali-tischfreigabe`
- **Ausgangsstand** `cf198f0fb594722363897a02376edb79ec0885be`

## Änderung

Die Migration `202612060001_charwali_startguthaben_und_ersatzbereitschaft.sql` legt beim Anlegen eines registrierten Spielerprofils serverseitig 200 Token an. Der Betrag entspricht den bisherigen Testdaten für die Registrierung. Der verzögerte Datenbanktrigger läuft innerhalb derselben Transaktion nach den übrigen Registrierungsschritten. Beim Anwenden der Migration erhalten registrierte Profile mit fehlender Zeile einmalig denselben Startbetrag. Der Primärschlüssel der Konto-ID und `ON CONFLICT DO NOTHING` schützen bei wiederholter Initialisierung auch Guthaben mit 0 Token samt übrigen Spielstandfeldern und Zeitstempel.

Sobald die Ersatzvermittlung abgeschlossen ist und der Tisch in die Bereitschaftsphase wechselt, setzt der Server die vermittelten Spieler auf „Bereit“. Das gilt auch bei zeitversetzter Vergabe mehrerer Sitze. Die übrigen Spieler bestätigen ihre Bereitschaft wie bisher.

## Lokale Ergebnisse

| Prüfung | Ergebnis |
| --- | --- |
| Registrierung und Wiederholung in PostgreSQL | Nach Commit existierte genau eine Zeile mit 200 Token. Nach Verbrauch auf 0 und erneutem Anlegen des Profils blieb der Spielstand bei 0 samt Zusatzfeld. |
| Bestandsmigration | Das synthetische Konto mit Profil und fehlender Zeile erhielt 200 Token. Konten, Profile, die vollständigen Spielstände mit 0 und 47 Token sowie der vorhandene Gebührenbeleg wurden vor und nach der Migration verglichen. Ein Profil ohne Auth-Konto erhielt kein Guthaben. |
| Ersatzvermittlung in PostgreSQL | Zwei Spieler wurden in Meldereihenfolge bei gestaffelten Rückmeldefristen vermittelt. Nach Abschluss waren beide Ersatzspieler bereit und die zwei bisherigen Mitspieler warteten. |
| Neuregistrierung im Browser | Das Ersatzkonto wurde über „Registrieren“ angelegt. Vor dem ersten Tischkontakt waren genau 200 Token gespeichert. Eine erneute Anmeldung in einem separaten Chromium-Kontext mit mobilem Bildschirmprofil ließ den vollständigen Spielstand unverändert. |
| Ersatzspieler im Browser | Nach der Vormerkung und Ablauf der realen 60-Sekunden-Rückmeldefrist öffnete sich der Tisch automatisch. Der Server meldete den Ersatzsitz als bereit, und im Ersatzbrowser war „Nicht mehr bereit“ sichtbar. Nur die drei übrigen Spieler klickten „Bereit“. |
| Buchungen im Browser | Bis zum Austeilen blieben 200 Token bestehen. Beim Austeilen wurden einmalig 5 Token abgezogen. Der Gebührenbeleg der abgeschlossenen Hand blieb identisch. |
| Fristen ohne verbundene Browser | Nach vier realen Aufdeckfristen wurde der Resttopf einmal als Gebühr gebucht. Alle Sitze waren frei und die Spielstände blieben erhalten. |
| Weitere SQL-Regressionen | Gebührenabrechnung, Tischfunktionen und Training bestanden. |
| Build und Lint | Erfolgreich. Vite meldete einen großen Bundle-Chunk. Oxlint meldete bestehende Warnungen. |

## Testumgebung und Wiederholung

Die Tests verwenden synthetische Konten in isolierten lokalen PostgreSQL-17.12-Datenbanken. Für den SQL-Bestandstest das Basisschema `tests/gebuehren/basisschema.sql` und die Migrationen bis `202612050011` laden. `tests/startguthaben/datenbank.sql` spielt danach die neue Migration ein und prüft Bestand und Initialisierung. `tests/aufdeckfristen/datenbank.sql` prüft die Ersatzvermittlung mit allen Migrationen und rollt seine Testdaten zurück.

Für `tests/aufdeckfristen/browser.mjs` werden zusätzlich GoTrue 2.199 mit automatischer E-Mail-Bestätigung, PostgREST 14.1, Chromium 156, Playwright und ein lokaler Vite-Build benötigt. `tests/spielerprofil/registrierung.sql` stellt im lokalen Basisschema den Profiltrigger und die Testtische bereit. Tisch 1 muss freigegeben sein. Die Testvariablen sind `CHARWALI_TEST_API`, `CHARWALI_TEST_APP`, `CHARWALI_TEST_SERVICE_KEY`, `CHARWALI_TEST_DB_CONTAINER` und bei Bedarf `CHARWALI_TEST_DB_NAME` sowie `CHARWALI_TEST_CHROMIUM`. Beide URLs müssen auf `127.0.0.1` zeigen. Der Testprozess ruft lokal dieselbe Fristenfunktion wie der geplante Datenbank-Worker auf.

Der gemeldete Bestand zu Saida wurde durch ein synthetisches Konto mit demselben Ausgangszustand nachgebildet. Der lokale Originalbestand stand in dieser Arbeitsumgebung nicht zur Verfügung.

Die Migration wurde ausschließlich in den isolierten Testdatenbanken angewendet. Es gab keinen Merge und kein Deployment.
