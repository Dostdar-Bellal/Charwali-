# CHARWALI · Testbericht zur Veröffentlichung

- **Datum** 6. Dezember 2026
- **Branch** `codex/charwali-tischfreigabe`
- **Ausgangscommit** `cfbb25acb1da52152272df87c2e536551fe28ab6`

## Ergebnisse

| Prüfung | Ergebnis |
| --- | --- |
| Neuinstallation und Kontoerstellung | Registrierte Konten erhalten genau eine Guthabenzeile mit 100 Token. Der vorhandene Nachtrag für Profile ohne Guthabenzeile legt bei einer neuen Migration ebenfalls 100 Token an. Profil ohne Auth-Konto erhält keine Zeile. |
| Upgrade von der ursprünglichen 200-Token-Migration | Der Test hat die ursprüngliche Migration aus dem Ausgangscommit eingespielt. Nach dem Upgrade blieben alle zuvor gespeicherten Zeilen einschließlich einer initialisierten 200-Token-Zeile vollständig erhalten. Die nächste Registrierung erhielt 100 Token. |
| Bestandsdaten | Vergleich aller Spalten für Konten, Profile, Guthaben und Gebührenbeleg im Startguthabentest bestanden. In den Guthaben-Testdaten bleiben 0, 47 und bereits initialisierte 200 Token erhalten. Auch beim erneuten Anlegen eines Profils bleiben 0 Token und zusätzliche Spielstandfelder erhalten. |
| Spiellogik und Buchungen | Lokale PostgreSQL-Regressionen für Spielgebühren, Einladungen und Tischfunktionen, Trainingsspiel, Aufdeckfristen und Ersatzvermittlung bestanden. |
| Glücksrad und Bonus | Lokale SQL-Regressionen für Wartezeiten, Authentifizierung und den einmaligen Infovideo-Bonus bestanden. Im Browser wurden zusätzlich das Infovideo, der Bonusdreh, der kostenlose Dreh, Ton, reduzierte Bewegung und Fehlerfälle geprüft. |
| Anzeigen und Rollen | Administratoren können Anzeigen anlegen, bearbeiten, aktivieren und deaktivieren. Die Lobby zeigt ausschließlich aktive Kampagnen innerhalb der Laufzeit. SQL-Tests prüfen auch vorzeitige und abgelaufene Kampagnen, ungültige Daten und HTTPS, Schreibversuche regulärer Spieler mit vorgetäuschten Admin-Metadaten und anonymen Zugriff. |
| Anzeigen im Browser | Bild, Wechsel auf Video, freiwilliger YouTube-Link, sichtbare Kennzeichnung „Anzeige“, fehlendes Autoplay und Ausblenden beim Deaktivieren geprüft. |
| Werbebelohnungen | Beide Angebote bleiben in der Oberfläche und im serverseitigen Status deaktiviert. Reguläre Konten haben keinen Zugriff auf die Nachweistabelle. Dasselbe Anbieterereignis kann nur einmal erfasst werden, auch über Konten oder Angebotsarten hinweg. Der lokale Nachweiseintrag löste keine Gutschrift aus. |
| Responsive Spielfläche | Karten, Pack-Auswahl, Spielernamen, Sortierzeit, Aufdeckbalken und Schaltflächen wurden in Hoch- und Querformat auf Geräteprofilen geprüft. Pack-Auswahl per Touch und Tastatur, Kartenrücknahme, Drag-and-drop auf Desktopprofilen und Aufdeckaktion wurden automatisiert ausgeführt. |
| PWA | Chromium meldete im persistenten Browserprofil keine Installierbarkeitsfehler. Manifest, Symbolgrößen, aktiver Service Worker und Offline-Hinweis geprüft. Der Service Worker speichert keine Spiel- oder Kontodaten. |
| Build, Lint, Vercel | `npm ci`, `npm run build` und `npm run lint` erfolgreich. Vite meldet einen JavaScript-Chunk über 500 kB. Oxlint meldet 69 Warnungen und keine Fehler. `vercel.json` gegen das veröffentlichte Vercel-Schema validiert. |

## Testumfang

Die SQL-Prüfungen liefen in isoliertem PostgreSQL mit synthetischen Konten und dem Basisschema des Repositorys. Die neuen Browserprüfungen liefen gegen den lokalen Produktionsbuild mit simulierten Supabase-HTTP-Antworten. Die Geräteprofile wurden in Chromium 156 und Playwright WebKit 27.2 geprüft. Die Viewports reichen von 320 bis 1440 CSS-Pixeln. Die bestehenden Browserregressionen mit mehreren Konten und einem durchgehenden Supabase-Stack wurden für diesen Bericht nicht ausgeführt. Geräteprofile prüfen Viewport und Eingabe in Browser-Engines. Eine Installation über die Systemoberfläche und Abnahme auf physischen Geräten stehen aus.

### Wiederholung

1. Für das Startguthaben eine isolierte Datenbank einrichten. Auth-Rollen und `auth.uid()` analog zu `tests/lobby/datenbank-regression.sh` anlegen. Das Basisschema und die Migrationen bis `202612050011` laden. `tests/startguthaben/datenbank.sql` wendet `202612060001` an und vergleicht den Bestand.
2. Für den separaten Upgrade-Pfad die Fassung von `202612060001` aus dem Ausgangscommit verwenden. Ein registriertes Konto mit 200 Token erzeugen. Danach `202612060002` anwenden und die vorherigen Guthabenzeilen vollständig vergleichen. Ein weiteres Konto registrieren und auf 100 Token prüfen.
3. Für den historischen Stand bis 202612060003 `tests/veroeffentlichung/datenbank.sql` verwenden. Der aktuelle Anzeigenentwurf-Test ist in `tests/api-rechte/datenbank.sh` enthalten. Für die Spielregressionen fünf freie Testtische mit vier Plätzen und den Einsätzen 5, 10, 20, 50 und 100 bereitstellen. Testdateien mit eigenen Daten in separaten Sitzungen ausführen.
4. Mit `VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build` bauen. `npm run preview -- --host 127.0.0.1` starten. Mit verfügbarer Installation von `playwright-core` die Tests `CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs` und `node tests/lobby/drehton-administratorname.mjs` ausführen. Für WebKit mit installiertem Playwright WebKit `CHARWALI_TEST_WEBKIT=1` setzen. Bei einer Test-App mit gleicher Adresse für API und Vorschau kann `CHARWALI_TEST_API` entfallen.

## Hinweise für die Freigabe

- Der Vercel-Build nutzt Vite, `npm ci`, `npm run build` und `dist`. Der Branch schaltet automatische Git-Deployments für `codex/charwali-tischfreigabe` über `git.deploymentEnabled` ab. Beim späteren Freigabetermin das vorgesehene Vercel-Projekt und den Produktionsbranch bestätigen. [Vercel Git-Konfiguration](https://vercel.com/docs/project-configuration/git-configuration#gitdeploymentenabled)
- Für einen freigegebenen Build `VITE_SUPABASE_URL` und den öffentlichen `VITE_SUPABASE_PUBLISHABLE_KEY` des vorgesehenen Supabase-Projekts hinterlegen. Die Produktionsdomain bei Supabase Auth als Site URL beziehungsweise erlaubte Rückleitungsadresse konfigurieren. Die freigegebenen Datenbankmigrationen in Versionsreihenfolge einspielen und auf der späteren Domain Anmeldung, PWA und Spielablauf prüfen.
- Anzeigen werden unter **Administration → Bezahlte Werbepartner verwalten** angelegt. Die Medien-Datei braucht eine direkt erreichbare HTTPS-Adresse. Für Videos ein Webformat wie MP4 mit H.264 verwenden. Links zu einem YouTube-Kanal oder einer Website kommen in das freiwillige Zielfeld. Datum und Uhrzeit werden in der Zeitzone des Geräts eingegeben und als UTC gespeichert. Die Lobby aktualisiert die Kampagnen spätestens beim nächsten regelmäßigen Abruf im Vordergrund, im Regelfall innerhalb von 30 Sekunden.
- Für belohnte Werbevideos fehlt noch der freigegebene Anbieter. Bei seiner Anbindung startet nur eine freiwillige Spieleraktion die Werbesitzung. Der Server bindet eine kurzlebige Sitzungs-ID an Konto und Angebot. Er prüft die Anbietersignatur oder fragt den Abschluss direkt beim Anbieter ab und gleicht Sitzung, Platzierung und Abschlussereignis ab. Anschließend reserviert eine Datenbanktransaktion die eindeutige Anbieterereignis-ID, prüft die angebotsspezifische Wartezeit und bucht die Belohnung einmalig. Die vorhandenen Wartezeiten betragen 15 Minuten für 10 Token und 30 Minuten für den zusätzlichen Dreh. Browser-Ereignisse wie Videoende oder das Schließen des Werbefensters sind kein Werbenachweis.

Die Änderungen wurden für eine spätere Freigabe vorbereitet. Im Rahmen dieser Arbeit gab es keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank.
