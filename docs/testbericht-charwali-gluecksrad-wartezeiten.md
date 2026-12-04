# Testbericht · Glücksrad und Werbewartezeiten

4. Dezember 2026 · Branch `codex/charwali-tischfreigabe` · Basis `962c8a2`

| Prüfung | Ergebnis |
| --- | --- |
| Freidreh im Browser | Lobby und Glücksrad zeigen 12 Stunden. Der Countdown beginnt nach dem Dreh bei rund 12 Stunden, bleibt nach Neuladen wirksam und gibt den Dreh bei Ablauf wieder frei. |
| Freidreh in PostgreSQL 16 | Die Sperre gilt vom letzten gebuchten Freidreh an. Ein vor 13 Stunden eingelöster Dreh sperrte vor der Migration und gab danach einen neuen Dreh frei. Wiederholungen mit derselben Anfrage-ID lieferten den ursprünglichen Gewinn. Parallele neue Anfragen führten zu genau einer Gutschrift. Die sechs Gewinnwahrscheinlichkeiten entsprachen dem Altbestand. |
| Werbeoptionen | Beide Buttons waren deaktiviert. Die Lobby zeigte einen zusätzlichen Dreh nach 30 Minuten und garantiert 10 Token nach 15 Minuten Wartezeit. PostgreSQL lieferte separate Fristen pro Konto und Belohnungsart. Eine gesetzte Werbefrist beeinflusste weder das andere Angebot noch den Freidreh. Direkte Tabellenzugriffe eines angemeldeten Spielers waren gesperrt. |
| Bestehende Daten | Synthetisches vor der Migration angelegtes Konto, Guthaben samt Zusatzfeld, Gebührenbuchung, Freidreh und eingelöster Videobonus blieben erhalten. Die bestehende Gebührenregression bestand. |
| Video und YouTube | Die Originaldatei lief im Browser. Vorspulen löste keinen Bonus aus. Vollständiges Abspielen schaltete den einmaligen Bonus auch bei laufendem Freidreh-Countdown frei. Nach der Einlösung blieb er nach Neuladen verbraucht. Beide YouTube-Links öffneten ihre bisherigen Ziele. Der Hinweis neben dem Video ordnet die dort eingeblendeten 24 Stunden als frühere Regel ein. |
| Build und Linter | Produktionsbuild erfolgreich. Linter mit 68 bestehenden Warnungen und ohne Fehler. |

## Testumgebung

- `bash tests/lobby/datenbank-regression.sh` lud alle Migrationen in einen temporären PostgreSQL-16-Container ohne Netzwerk. Die Tests verwendeten synthetische Konten und Daten.
- Der Chromium-Test `node tests/lobby/drehton-administratorname.mjs` lief mit Playwright gegen den lokalen Produktionsbuild. Er fing alle Supabase-Anfragen ab. Der separate Browserlauf mit einem vollständigen lokalen Supabase-Stack und der Vier-Spieler-Browserlauf wurden nicht wiederholt.
- Für den lokalen Build wurden `npm ci`, `VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=charwali-test npm run build` und `npm run preview -- --host 127.0.0.1 --port 4173 --strictPort` verwendet. Playwright und Chromium wurden separat bereitgestellt.

Die Migration ergänzt die Werbehistorie und ersetzt die beiden Funktionen für das kostenlose Glücksrad. Sie schreibt keine bestehenden Buchungen um. Sortierzeit und Spiellogik wurden bei der Änderung nicht bearbeitet. Die Online-Datenbank wurde für keine Prüfung verwendet.
