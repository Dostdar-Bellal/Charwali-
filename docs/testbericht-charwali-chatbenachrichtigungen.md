# CHARWALI · Tischchat-Benachrichtigungen

**Branch** `codex/charwali-tischfreigabe` · **Ausgangscommit** `ca8c9f3`

| Prüfung | Beobachtung |
| --- | --- |
| Ungelesene Chatnachrichten und Smileys | Eine eingehende Nachricht und ein Smiley ergaben den roten Zähler 2 und einen grün leuchtenden Tischchatbutton. Ein eigener Smiley löste weder Zähler noch Ton aus. Wiederholte Abrufe zählten dieselben Einträge nur einmal. Das Öffnen des Chats löschte den Zähler und das Leuchten. |
| Benachrichtigungston | Mit freigegebenem Browseraudio war bei einem Abruf mit neuen Ereignissen genau ein kurzer Ton geplant. Bei ausgeschaltetem Benachrichtigungston blieb der Zähler sichtbar und das Audio stumm. Beim ersten Laden eines vorhandenen Verlaufs ertönt kein Ton. |
| Fünf-Sekunden-Smiley | Die Reaktion erschien direkt am Spielernamen. Sie blieb ab dem Empfang fünf Sekunden sichtbar. Danach war sie im Tischchat weiterhin lesbar. Für Smileys gilt das bestehende serverseitige Verlaufsfenster von fünf Minuten. |
| Stummschaltung | Nachrichten und Smileys eines stummgeschalteten Spielers blieben beim Empfänger ohne Ton, Badge und Reaktion am Spielernamen. Nach dem Aufheben war der Verlauf wieder sichtbar. Alte Einträge lösten dabei keinen neuen Hinweis aus. |
| Sperre und Wiederfreigabe | Während der Hand blieben Verlauf, Benachrichtigungen und Smiley-Auswahl gesperrt. Nach der Wiederfreigabe war der erlaubte Verlauf verfügbar. Bereits gelesene Einträge lösten weder Zähler noch Ton erneut aus. |
| Regressionen | Browserprüfungen für Namen, Flaggen, RTL-Text, Melden, Lobby, Spielfläche und PWA. Die Datenbankregressionen für Kommunikation, Gebühren, Offline-Fristen und Guthaben bestanden. |

Die Benachrichtigungseinstellungen und der Lesestand sind clientseitig. Nach einem vollständigen Seitenneustart kann der noch verfügbare Verlauf wieder als ungelesen erscheinen. Der Ton nutzt den bestehenden Spiel-Audiokontext. Nach einem Neustart kann dessen Freigabe eine Interaktion wie den Tischbeitritt oder das Öffnen des Chats erfordern.

## Testumgebung

Chromium mit lokalem Produktionsbuild und simulierten Supabase-HTTP-Antworten. Die Layoutprüfung der Benachrichtigung lief mit 390 CSS-Pixeln. Der Audiotest prüfte den Web-Audio-Aufruf. PostgreSQL-Regressionen liefen in einem temporären lokalen Container. Der Produktionsbuild lief mit der bestehenden Vite-Warnung zur Chunkgröße. Oxlint meldete 69 Warnungen und keine Fehler.

```sh
bash tests/lobby/datenbank-regression.sh
VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build
npm run preview -- --host 127.0.0.1
# In einem zweiten Terminal mit Chromium und playwright-core
CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs
```

Die Änderung betrifft die Oberfläche. Datenbankschema, Kommunikationserlaubnis, Guthaben und Spielregeln wurden nicht geändert. Es gab keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank.
