# Testbericht · Kostenlose Token verdienen

4. Dezember 2026 · `codex/charwali-tischfreigabe` · Ausgangscommit `a3e2e03`

## Umsetzung und Prüfergebnisse

| Funktion | Lokale Prüfung |
| --- | --- |
| Tägliches Glücksrad | Der bestehende Server-Endpunkt und die Gewinnchancen blieben unverändert. PostgreSQL bestätigte die Sperre von 24 Stunden und die einmalige Gutschrift. Im Browser bestanden Drehung, Gewinnton und Countdown. |
| Zugang bei jedem Guthaben | Die Lobby zeigte den Bereich bei 0 und bei positivem Guthaben. Bei 0 Token erschien zusätzlich ein direkter Hinweis mit Sprunglink. Nach der Gutschrift verschwand der Hinweis, der Bereich blieb sichtbar. |
| CHARWALI-Informationsvideo | Chromium spielte das mitgelieferte, stumme 16-Sekunden-MP4 ab. Ein Sprung ans Ende reichte nicht für die Freigabe. Die vollständige Wiedergabe schaltete den Bonus frei. Die Freigabe blieb nach Neuladen erhalten. |
| Einmaliger Bonusdreh | Im Browser ließ sich der Bonus bei laufender Tagessperre einlösen. Das Guthaben wurde aktualisiert und nach Neuladen war die Belohnung als eingelöst markiert. PostgreSQL prüfte zu frühe und übersprungene Videoabschnitte, Kontoabgrenzung, den Rollback bei Zahlenüberlauf sowie gleichzeitige Einlösungen und einen parallelen täglichen Dreh. Das Guthaben enthielt am Ende genau einen Videogewinn und einen Tagesgewinn. Zusätzliche Guthabenfelder blieben erhalten. |
| YouTube | Der rote Button verweist auf `https://www.youtube.com/@Bellaljan99`. Der Browser testete die Video-Belohnung, ohne den Link aufzurufen. |
| Werbeoptionen | Beide Optionen wurden im Browser als deaktiviert geprüft. PostgreSQL bestätigte, dass Werbedrehungen deaktiviert sind. Es gab keine Werbeaufrufe und keine simulierten Werbebestätigungen. |
| Build und Gebührenregression | Produktionsbuild erfolgreich. Linter mit Status 0 und 68 vorhandenen Warnungen. Der vorhandene SQL-Gebührentest bestand. |

## Infovideo und Buchung

Das MP4 und das Vorschaubild werden mit der App ausgeliefert. Im Browser
prüft der Player die zusammenhängend abgespielten Bereiche und das
Wiedergabeende. PostgreSQL akzeptiert pro angemeldeter Konto-ID nur die
aufeinanderfolgenden Videoabschnitte mit serverseitig gemessenen
Mindestabständen und einer Gesamtdauer von mindestens 16 Sekunden. Diese Prüfungen erschweren Überspringen und sofortiges
Einlösen. Ein selbst gehostetes Browser-Video kann menschliche
Aufmerksamkeit nicht beweisen. Eigene Clients können nach Ablauf der
Mindestzeiten Browser-Ereignisse nachbilden.

Fortschritt und Einlösung werden pro Konto gespeichert. Der Bonusdreh
sperrt bei der Einlösung dieselbe Guthabenzeile wie der tägliche Dreh und
die Spielabrechnung. Guthaben und Einlösungsbeleg werden gemeinsam
verbucht oder zurückgerollt. Ein Wiederholungsaufruf liefert den bereits
gebuchten Gewinn, ohne das Guthaben erneut zu erhöhen.

## Schnittstelle für einen späteren Werbeanbieter

Die Lobby unterscheidet zwei Platzierungen. Die Auswahl ist vor dem
Start eines Werbevideos an das angemeldete Konto zu binden:

| Platzierung | Leistung nach Anbieterbestätigung |
| --- | --- |
| Werbevideo ansehen | Garantiert 10 Token |
| Werbevideo und Glücksrad | Genau eine zusätzliche Drehberechtigung |

Für die Aktivierung muss ein Backend-Adapter eine signierte
Server-Bestätigung oder eine Bestätigung über die serverseitige API des
gewählten Anbieters prüfen. Er muss Anbieter, Ereignis-ID, Platzierung,
Abschlussstatus und die zuvor serverseitig dem Konto zugeordnete Sitzung
abgleichen. Erst dann darf eine Transaktion das Ereignis unter einem
eindeutigen Schlüssel aus Anbieter und Ereignis-ID journalisieren und die
feste Gutschrift oder die einmalig verbrauchbare Drehberechtigung
verbuchen. Der Betrag darf nicht aus dem Browser stammen. Die
Drehberechtigung darf die tägliche Sperre weder nutzen noch ändern.
Mit diesem Stand existiert kein aufrufbarer Endpunkt für Werbeprämien.

## Wiederholung

1. `npm ci` ausführen und zusätzlich Chromium und `playwright-core`
   für die Browserprüfung bereitstellen.
2. Mit `VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=charwali-test npm run build`
   bauen und mit `npm run preview -- --host 127.0.0.1 --port 4173 --strictPort`
   lokal starten. Der Browsertest verwendet den echten Player und fängt
   die lokalen API-Anfragen mit synthetischen Konten ab.
3. `node tests/lobby/drehton-administratorname.mjs`,
   `bash tests/lobby/datenbank-regression.sh` und `npm run lint` ausführen.
   Der Datenbanktest nutzt einen temporären PostgreSQL-16-Container ohne
   Netzwerk und ohne veröffentlichte Ports.

Es wurden keine bestehenden Konten oder Guthaben verändert. Die
Online-Datenbank wurde nicht verwendet und es wurde kein Deployment
ausgelöst.
