# Charwali · Profilbearbeitung und Unicode-Schriften

Lokaler Test vom 5. Dezember 2026 auf `codex/charwali-tischfreigabe`, ausgehend von `c8713e0`.

| Prüfung | Ergebnis |
| --- | --- |
| Profilmigration mit Bestandskonto | Vor der Migration wurden das Testkonto `Nasir60`, 480 Token und ein Administrator-Eintrag angelegt. Nach der Migration ließ sich der Name in `نصیر` ändern. Afghanistan und anschließend Deutschland ließen sich speichern. Konto-ID, vollständiger Spielstand samt Zeitstempel und Administratorrechte blieben erhalten. |
| Anmeldung und Profil in Chromium | Vier getrennte Sitzungen. Das Profil von `Nasir60` zeigte nach der Bearbeitung `نصیر`. Land und Flagge wechselten von Afghanistan zu Deutschland und zurück. Nach Abmeldung, Anmeldung mit der bisherigen E-Mail und demselben Passwort sowie Neuladen wurde der gespeicherte Name angezeigt. Die Tests verglichen auch die Auth-Kontozeile, den Spielstand, den Administrator-Eintrag und die Bonusdaten vor und nach der Bearbeitung. |
| Schrift und Schreibrichtung | Chromium lud für `نصیر` die lokal von Vite ausgelieferte Noto Sans Arabic. Persische und paschtunische Namen wurden rechts nach links angezeigt. Die Lobby speicherte außerdem Namen in kyrillischer, chinesischer, japanischer, koreanischer und Devanagari-Schrift. Für andere Schriften verwendet der Browser die verfügbaren Systemschriften. Die Darstellung auf physischen Mobilgeräten wurde nicht geprüft. |
| Spieltisch und Validierung | Vier Sitzpositionen, Kartengeber, Aufdecken und Gewinneranzeige geprüft. Zwei Sitzungen emulierten iPhone 13 und Pixel 7. Leere Namen, unerlaubte unsichtbare Zeichen, doppelte Namen und Profiländerungen bei belegtem Sitz wurden abgewiesen. |
| Build und Regression | Vite-Produktionsbuild, gezielter Oxlint-Lauf und `git diff --check` erfolgreich. Die lokale SQL-Suite prüfte auch Gebühren, Videobonus und parallele Freispiele. |

## Lokal wiederholen

PostgreSQL 16.16, GoTrue 2.177.0, PostgREST 12.2.12 und Chromium 156 wurden mit synthetischen Konten verwendet. Die Einrichtung für GoTrue und den Vier-Browser-Test steht im [bisherigen Profil-Testbericht](testbericht-charwali-spielerprofil.md). Die SQL-Suite legt den Altbestand selbst vor der Profilmigration an.

```bash
npm ci
npm run build
npm exec -- oxlint src/App_neu.jsx src/spielerprofil.js tests/spielerprofil/vier-browser.mjs
bash tests/lobby/datenbank-regression.sh
```

Die Profilmigration wurde für diesen Test ausschließlich lokal ausgeführt.
