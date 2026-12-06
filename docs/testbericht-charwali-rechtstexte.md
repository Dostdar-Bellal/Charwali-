# CHARWALI · Testbericht zu den Rechtstexten

**Zweig** `codex/charwali-tischfreigabe` · **Ausgangscommit** `8175379`

| Prüfung | Beobachtung |
| --- | --- |
| Drei Dokumente in zwei Sprachen | Impressum, Datenschutz und Nutzungsbedingungen waren direkt ohne Anmeldung erreichbar. Der Sprachwechsel führte zur entsprechenden Sprachfassung desselben Dokuments. Beide Sprachen kennzeichneten die Texte als Entwurf. |
| Navigation und Darstellung | Links auf der Anmeldeseite und in der Spielehalle. Chromium prüfte alle sechs Fassungen bei 320, 810 und 1440 CSS-Pixeln auf horizontalen Überlauf. |
| Betreiberkonfiguration | Ohne Variablen zeigte der Build einen Hinweis. Mit vollständigen fiktiven Werten zeigte er Name, Anschrift und einen anklickbaren E-Mail-Kontakt. Die bestätigten privaten Betreiberangaben wurden weder im Quellcode noch in Testdaten oder Dokumentation gespeichert. |
| Registrierung und Anmeldung | Das unmarkierte Kontrollkästchen sperrte die Registrierung. An- und Abwählen änderte den Zustand korrekt. Nach Bestätigung enthielt der simulierte Supabase-Registrierungsaufruf den Versionswert der Nutzungsbedingungen. Die Schaltfläche für die normale Anmeldung blieb unabhängig davon aktiv. |
| Kommerzielle Angebote | Der Browser lud weder die Anzeigen-Tabelle noch die öffentliche Anzeigenansicht. Auch im Administrationsmodus erschienen weder bezahlte Anzeigen noch deren Verwaltungsbereich. Die Werbebelohnungen und Token-Käufe blieben deaktiviert. |
| Regressionen | Produktionsbuilds mit und ohne fiktive Betreiberwerte und die Chromium-Veröffentlichungssuite für Lobby, Spielansicht und PWA bestanden. Die abschließende PostgreSQL-Regression bestand ebenfalls, einschließlich des Bestandsschutzes sowie der Kommunikations-, Gebühren-, Offline- und Videobelohnungsfälle. Oxlint meldete 69 bestehende Warnungen und keine Fehler. |

## Umgebung und Wiederholung

Chromium mit lokalem Vite-Produktionsbuild und simulierten Supabase-HTTP-Antworten. Die Viewports entsprechen einem kleinen Smartphone, Tablet und Desktop. Für die lokale Wiederholung mit fiktiver Betreiberkonfiguration die Variablen aus [der Einrichtungsanleitung](rechtstexte-veroeffentlichung.md) setzen. Der Test erwartet dann `Fiktiver Betreiber` als Namen und `test@example.invalid` als Kontakt. Für einen Build ohne Betreiberangaben `CHARWALI_TEST_BETREIBER_NICHT_KONFIGURIERT=1` beim Test setzen.

```sh
VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build
npm run preview -- --host 127.0.0.1
# In einem zweiten Terminal mit Chromium und playwright-core, für den Build ohne Betreiberwerte
CHARWALI_TEST_BETREIBER_NICHT_KONFIGURIERT=1 node tests/veroeffentlichung/rechtstexte.mjs
CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs
bash tests/lobby/datenbank-regression.sh
```

Dieser Stand enthält keine Datenbankmigration. Die Änderungen wurden in isolierten lokalen Tests geprüft. Es gab keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank. Die juristische Freigabe und projektbezogene Prüfung bleiben offen.
