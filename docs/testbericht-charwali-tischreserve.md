# CHARWALI · Testbericht zur automatischen Tischreserve

- **Datum** 6. Dezember 2026
- **Entwicklungszweig** `codex/charwali-tischfreigabe`
- **Ausgangscommit** `a54b27c81dba167a298186abad462c042e3c20cf`

| Prüfung | Ergebnis |
| --- | --- |
| Reserve in allen fünf Einsatzstufen | Nach dem Upgrade und nach jeder Beitrittsserie gab es bei 5, 10, 20, 50 und 100 Token jeweils einen vollständig freien, aktiven Tisch. Zusätzliche Tische erhielten vier freie Sitzplätze und eine eindeutige Kennung. |
| Gleichzeitige Tischbeitritte und Tischanlage | Zwei Serien mit jeweils 20 parallelen authentifizierten Beitritten bestanden. Je vier Konten belegten pro Tisch die Plätze 1 bis 4 genau einmal. Pro Einsatzstufe kam je Serie genau ein neuer Tisch hinzu. Zwei parallele Beitritte an verschiedenen freien Tischen derselben Stufe reaktivierten genau eine Reserve. Ein Konto konnte sich bei konkurrierenden Anfragen nur an einen Tisch setzen. |
| Transaktionsabbruch | Ein zurückgerollter Beitritt hinterließ weder einen belegten Platz noch einen reaktivierten Tisch. |
| 15-Minuten-Grenze | Kurz vor 15 Minuten blieb der Zusatzbestand aktiv. Nach Ablauf deaktivierte der Worker zusätzliche freie Tische. Einen anderweitig gesperrten Tisch übersprang er und prüfte ihn beim nächsten Lauf erneut. Die letzte freie Reserve blieb aktiv. |
| Wiedernutzung | Ein deaktivierter Tisch verschwand aus der Lobby und wies einen Beitritt aus einer veralteten Ansicht zurück. Die Reaktivierung verwendete dieselbe UUID, Tischnummer und Gruppenkennung. |
| Schutz laufender Vorgänge | Die Tischpflege ließ die vollständigen Spielstände, Sitze, Einladungen und Ersatzwartelisten unverändert. Ein laufendes Spiel und ein Tisch mit Ersatzwarteliste blieben auch bei leerer Sitzliste aktiv. Die bestehende Einladung konnte nach der Tischpflege eingelöst werden. Die SQL-Regressionen für Einladungen, Spielgebühren, Training, Aufdeckfristen und Anzeigen bestanden. |
| Konten, Guthaben und Gebühren | Vollständiger Zeilenvergleich vor und nach Migration sowie nach Beitritten und Tischpflege. Auth-Konten, Profile, Guthaben einschließlich eines Nullguthabens mit zusätzlichen JSON-Feldern und das Gebührenjournal blieben identisch. |
| Server und Datenvolumen | Die Beitrittsserien dauerten im letzten lokalen Lauf einschließlich Sitzungsaufbau 89 bzw. 146 ms. 20 parallele Lobbyabrufe bei 100 zusätzlichen aktiven und 1.000 inaktiven Tischen dauerten zusammen 82 ms. Die Antworten enthielten ausschließlich aktive Tische. |
| Lobby auf PC und Handy | Chromium bei 320, 390, 844 und 1440 CSS-Pixeln. Fünf geordnete Einsatzgruppen, Auswahl von Tisch 1-B, Entfernen und Wiederanzeigen per Lobby-Aktualisierung sowie Seitenbreite ohne horizontales Abschneiden geprüft. Die Veröffentlichungsregression prüfte zusätzlich die Spielfläche im Hoch- und Querformat, Anzeigen und PWA. Die Browserregression für Anzeigenamen, Infovideo und Glücksrad bestand ebenfalls. |
| Build und Lint | Produktionsbuild erfolgreich. Vite meldet weiterhin den JavaScript-Chunk über 500 kB. Oxlint meldet 69 Warnungen und keine Fehler. |

## Verhalten im Betrieb

- PostgreSQL serialisiert die Reserveanlage je Einsatzstufe und verwendet die bestehenden Sperren für Tisch und Konto. Die Tischpflege überspringt gesperrte Tische. Partielle Indizes unterstützen die Auswahl aktiver und inaktiver Tische, die Kontoprüfung sowie die Suche nach offenen Ersatzmeldungen.
- Der Worker läuft mit `pg_cron` einmal pro Minute. Die Frist beginnt, sobald die vollständige Leere erfasst wurde. Der erste Lauf nach 15 Minuten kann einen überzähligen Tisch ausblenden. Bei konkurrierenden Vorgängen kann sich die Deaktivierung verschieben.
- Im Vordergrund ruft die Lobby alle fünf Sekunden einen gemeinsamen Datenbank-Snapshot ab. Beim Wechsel in den Vordergrund lädt sie sofort neu. Tischvorschauen fragen die Belegung nur für den ausgewählten Tisch ab. Die Lobby überträgt keine fremden Konto-IDs.
- Für die spätere Freigabe gehört die Migration `202612060003_charwali_tischreserve.sql` vor den dazugehörigen Frontend-Build. Im Zielsystem ist der Zeitplan `charwali-tischreserve` in `cron.job` zu prüfen.

## Testumgebung und Wiederholung

1. In einer isolierten PostgreSQL-Instanz mit `pg` für Node.js den Test `CHARWALI_TEST_PG=postgresql://agent@127.0.0.1:55440/postgres node tests/tischreserve/datenbank.mjs` ausführen. Er erstellt und entfernt eine eigene Testdatenbank. Die lokalen Läufe verwendeten PostgreSQL 16.16 mit dem Basisschema und synthetischen Konten.
2. Mit `VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=lokaler-test npm run build` bauen und `npm run preview -- --host 127.0.0.1` starten. Mit verfügbarem `playwright-core` und Chromium `CHARWALI_TEST_API=http://127.0.0.1:54321 node tests/veroeffentlichung/browser.mjs` ausführen. Mit denselben Einstellungen lässt sich auch `tests/lobby/drehton-administratorname.mjs` ausführen.
3. Der lokale SQL-Test führt den Worker direkt aus und setzt Testzeitstempel für die Fristprüfung. Die tatsächliche Ausführung durch `pg_cron` im Supabase-Zielsystem, die Mehrbrowser-Tests gegen einen durchgehenden Supabase-Stack und Produktionslast bleiben offen. Die Browserläufe verwenden simulierte HTTP-Antworten und Viewport-Profile. Die lokalen Laufzeiten sind Messwerte der Testumgebung.

Die Umsetzung und Tests liefen lokal. Es gab keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank.
