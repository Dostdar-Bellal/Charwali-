# CHARWALI · Spielerprofil und Unicode-Namen

Getestet am 5. Dezember 2026 auf `codex/charwali-tischfreigabe`, ausgehend von `3a2d5b7`.

## Umfang

| Prüfung | Ergebnis |
| --- | --- |
| Registrierung, Lobby und Anmeldung | Vier voneinander isolierte Chromium-Sitzungen mit eigenen E-Mail-Adressen. Die Registrierung lief über lokales GoTrue. `نصیر`, `پښتو ۱۲`, `Élodie 19` und `Müller & Co. 7` wurden mit erwarteter Schreibrichtung angezeigt. Nach der Änderung auf `نصیر ۴۲` funktionierte die erneute Anmeldung mit derselben E-Mail und demselben Passwort. Benutzer-ID und Profil blieben nach Neuladen erhalten. |
| Profil bearbeiten | Name, Land und Flagge in der Lobby gespeichert. Abbrechen verwarf den Entwurf. Nach dem Beitritt war die Bearbeitung ausgeblendet. Direkte Speicheranfragen an die lokale Supabase-API wurden für sitzende Spieler abgelehnt. |
| Unicode und Texteingabe | In der Lobby wurden zusätzlich kyrillische, chinesische, japanische, koreanische und Devanagari-Namen sowie ein persischer Name mit ZWNJ gespeichert und geprüft. Ein Name mit HTML-ähnlichem Text erschien wörtlich. Leerwerte, ZWSP und ein Bidi-Steuerzeichen wurden abgelehnt. |
| Eindeutigkeit | `ÉLODIE 19` und die zerlegte Schreibweise `E\u0301LODIE 19` wurden abgelehnt. Bei zwei parallelen Anfragen mit `Straße Nord` und `STRASSE NORD` ließ PostgreSQL genau eine Änderung zu. |
| Spieltisch und Meldungen | Die vier Namen saßen in jeder Sitzung an den erwarteten relativen Positionen. Die Spielfläche blieb links-nach-rechts ausgerichtet. Geprüft wurden gezogene Karten, Kartengeber, Austeil- und Aufdeckmeldung sowie Rundengewinner und Sieger-Markierung. Die Screenshots zeigten verbundene arabische Buchstaben und korrekt angeordnete Ziffern. |
| Smartphone-Ansicht | Zwei der vier Chromium-Sitzungen emulierten iPhone 13 (390 × 844 CSS-Pixel) und Pixel 7 (412 × 839 CSS-Pixel). Lobby, Tisch und Gewinneransicht wurden geprüft. |
| Kontobestand | Beim Profilwechsel blieben die Auth-Kontozeile einschließlich Passwort-Hash, Benutzer-ID, Token-Guthaben und weitere Spielstandfelder, Administrator-Eintrag, eingelöster Videobonus sowie Gewinnhistorie und nächster kostenloser Dreh identisch. |
| Build und SQL-Regression | Vite-Produktionsbuild, gezielter Oxlint-Lauf und die vorhandene lokale Gebühren- und Bonusregression waren erfolgreich. |

## Testumgebung

Chromium 156, PostgreSQL 16, GoTrue 2.177 und PostgREST 12.2 liefen lokal mit synthetischen Konten. Der Client erhielt Tisch- und Spielzustand per Polling. Die Smartphone-Prüfung verwendete Chromium-Emulation.

Für einen erneuten Lauf eine leere lokale GoTrue-Datenbank mit dem Basisschema `tests/gebuehren/basisschema.sql`, den regulären Migrationen, `tests/gebuehren/standardkarten.sql` und `tests/spielerprofil/registrierung.sql` vorbereiten. Die Registrierung mit E-Mail-Autobestätigung aktivieren. Vite mit der lokalen API-Adresse und einem lokalen Testschlüssel starten. Der Browsertest benötigt `playwright-core`, Chromium und Zugriff auf den lokalen PostgreSQL-Container.

```bash
CHARWALI_TEST_API=http://127.0.0.1:54321 \
CHARWALI_TEST_APP=http://127.0.0.1:3000 \
CHARWALI_TEST_DB_CONTAINER=charwali-profile-db \
node tests/spielerprofil/vier-browser.mjs

bash tests/lobby/datenbank-regression.sh
```

`CHARWALI_TEST_CHROMIUM` kann den Browserpfad und `CHARWALI_TEST_SCREENSHOTS` ein lokales Verzeichnis für Screenshots angeben.

Die neue Migration liegt auf dem Arbeitsbranch. Sie wurde nur lokal ausgeführt. Der eindeutige Unicode-Index wird in einer Transaktion angelegt. Falls der erweiterte Vergleich in einem späteren Zielbestand bestehende Namenskollisionen findet, bricht die Migration ohne Änderungen an den Konten ab.
