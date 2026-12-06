# CHARWALI · Tischkommunikation, Lobby-Feedback und Werbevideos

## Verhalten

- Der Tischchat ist für tatsächlich sitzende Spieler an normalen Spieltischen verfügbar. Ein späterer Mitspieler erhält keine vor seinem Eintritt verschickten Nachrichten.
- Freitext und Smileys sind zwischen Händen verfügbar. Die Datenbank verwendet die bestehende Spiellogik für offene Hände und berücksichtigt dabei auch bereits gebuchte Einsätze bei Phase `bereit`.
- Die Chatliste zeigt die jüngsten Nachrichten des eigenen Sitzaufenthalts. Smileys erscheinen rund drei Sekunden am Spielernamen. Die Kurzreaktion lässt sich anschließend noch für fünf Minuten im aufgeklappten Chat melden.
- Die Oberfläche stellt Nachrichten als Text in ihrer jeweiligen Schreibrichtung dar. Die Datenbank beschränkt Freitext auf 280 Zeichen, sperrt Weblinks mit `http(s)` oder `www` sowie Steuerzeichen und begrenzt die Sendefrequenz. Das Stummschalten blendet die Beiträge einer Person in der eigenen App-Sitzung aus. Meldungen gehen mit dem Nachrichteninhalt und dem Kontext an die Administration.
- Die vier Feedback-Kategorien in der Lobby sind Lob, Kritik, Verbesserungsvorschlag und Technisches Problem. Die Administration sieht Datum, Absender, Kategorie, Nachricht und Status. Bearbeitungsstatus sind Offen, In Bearbeitung und Erledigt.
- Die Migration legt eigene Tabellen und Funktionen für die Kommunikation an. Chat, Smileys, Meldungen und Feedback buchen keine Token.

## Prüfungen

| Prüfung | Abdeckung |
| --- | --- |
| Isoliertes PostgreSQL 16 | Lesen durch die vier Mitspieler, Ablehnung von Fremdzugriff, neuer Sitz ohne alten Verlauf, private Tabellen, UTF-8 und Flagge, Wiederholungslimit, Verbot von Links und Bidi-Steuerzeichen, vordefinierte Smileys, Sperre für eine laufende und eine bereits gebuchte Hand, Meldung ohne Doppelanlage, Admin-Berechtigung, Statusänderung und unveränderte Guthaben. |
| Chromium mit simulierten Supabase-Antworten | Eingeklappter Tischchat unter der Spielfläche, RTL-Text, Flagge, Smiley am Spielernamen mit Ablauf, Stummschalten, Melden, Sperre in der Hand, kein Tischchat in der Lobby, Feedback und Änderung des Bearbeitungsstatus. Hinzu kommen die bestehenden Lobby-, Spielflächen-, Werbe- und PWA-Regressionen. |
| Produktionsbuild und Lint | Vite-Build erfolgreich mit der bestehenden Warnung zur Chunkgröße. Oxlint meldete 69 Warnungen und keine Fehler. |
| Video | Beide Dateien mit FFmpeg dekodiert, Video- und Audiospuren, Auflösung und exakte Dauer geprüft. Stichproben der Szenen visuell geprüft. |

Die Tests liefen lokal im Entwicklungsworkspace. Der Browser verwendete einen lokalen Build mit simulierten HTTP-Antworten. Die persönliche Windows-Supabase-Instanz und die Online-Datenbank wurden nicht verwendet. Es gab keinen Merge mit `main` und kein Deployment.

```sh
bash tests/lobby/datenbank-regression.sh
VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build
npm run preview -- --host 127.0.0.1
# In einem zweiten Terminal mit installiertem playwright-core und Chromium
CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs
```
