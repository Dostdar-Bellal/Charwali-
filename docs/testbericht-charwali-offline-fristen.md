# CHARWALI · Offline-Fristen und Wiederaufnahme

**Branch** `codex/charwali-tischfreigabe` · **Ausgangscommit** `7b21d9b`

## Fehler und Korrektur

Ein gebuchtes Spiel in `neuerGeber` wartete auf die Verteilaktion des Kartengebers. Der Datenbank-Worker konnte erst ab der Sortierphase übernehmen. Die Migration `202612060005_charwali_offline_fristen.sql` erweitert den vorhandenen sekündlichen Worker.

- Vor der Einsatzbuchung kann der Worker einen Sitz ab 60 Sekunden seit dem letzten serverseitig registrierten Lebenszeichen freigeben. Solange der Platz erhalten ist, stellt die Lobby ihn nach der Anmeldung wieder her. Ein Client meldet sich beim Wiedereintritt und anschließend alle 15 Sekunden. Die Frist beginnt mit dem letzten empfangenen Lebenszeichen, da ein Browserabbruch der Datenbank keinen verlässlichen exakten Zeitpunkt meldet.
- Ab 15 Sekunden in `neuerGeber` übernimmt der Worker die Verteilung. Der Kartengeber kann vorher manuell verteilen. Beide Wege verwenden dieselbe Tisch- und Spielzeilensperre und dieselbe Verteilroutine. Der Pfad benutzt den gebuchten Topf und ruft die Einsatzbuchung nicht auf.
- Für bereits wartende, konsistent gebuchte Hände gelten dieselben Prüfungen. Erforderlich sind die bestehende Hand-ID, die vier ursprünglichen Sitze, die erste Runde, ein gültiger Geber und ein vollständiger gebuchter Topf. Widersprüchliche Altstände bleiben zur Prüfung stehen. Bei einem gebuchten Gleichstand und vier inaktiven Sitzen kann der Worker die Geberziehung mit den vorhandenen Gleichstandskandidaten wiederholen.
- Nach dem Verteilen übernimmt die bestehende Sortier-, Aufdeck- und Ersatzlogik. Wenn alle vier Spieler alle Aufdeckfristen der Runde versäumen, verbucht sie den restlichen Topf einmal nach der vorhandenen Regel und gibt die Sitze frei. Nach erneuter Platznahme sind Chat und Smileys wieder verfügbar.
- Nach einem Browserneustart ermittelt die Lobby den Sitz aus der Datenbank. Die Anzeige liest den tatsächlich gebuchten Topf der Hand aus dem Spielstand.

## Prüfumgebung

Das echte Browser-Szenario verwendet Chromium, PostgreSQL 16.16 mit `pg_cron` 1.6.8, GoTrue 2.184.0, PostgREST 12.2.12 und einen lokalen Vite-Produktionsbuild. Die Spielfortschritte im Szenario werden über HTTP-Polling beobachtet. Die Datenbank führt den bestehenden `charwali-fristen`-Job im Sekundentakt selbst aus. Im eigentlichen Offline-Abschnitt sind sämtliche Spielkontexte und der Chromium-Prozess geschlossen.

Die SQL-Regression simuliert für Grenzfälle gezielt alte Zeitstempel. Sie enthält einen Altstand mit bereits gebuchten 20 Token und fehlender Revision, eine Abweichung im gebuchten Topf, die Fortsetzung einer Gleichstandshand, die manuelle Verteilung vor Ablauf und die Prüfung auf genau eine Gebührenbuchung. Der Browser-Test wartet die tatsächlichen Fristen ab.

Ein separater Upgrade-Test erzeugte die Blockade bereits mit dem vorherigen Migrationsstand. Die alte Worker-Version ließ `neuerGeber` mit 20 Token stehen. Der Zeilenvergleich direkt nach dem Upgrade bestätigte identische Spiel-, Sitz- und Gebührenzeilen. Der neue Worker verteilte anschließend mit derselben Hand-ID und demselben Topf. Die Guthabenzeilen blieben dabei identisch.

## Ergebnisse

| Prüfung | Beobachtung |
| --- | --- |
| Rechtzeitige Rückkehr vor Spielbeginn | Nach Schließen und erneuter Anmeldung in einem frischen Chromium-Kontext blieben Sitz und Eintrittsnummer erhalten. Die Datenbank registrierte ein neues Lebenszeichen. |
| Ausbleibende Rückkehr | Kurz vor 60 Sekunden war derselbe Sitz belegt. Nach 60 Sekunden seit dem letzten Lebenszeichen entfernte `pg_cron` genau diesen Sitz. Alle vier Konten behielten jeweils 100 Token. |
| Browserneustart mit gebuchter Hand | Nach komplettem Neustart von Chromium und Neuanmeldung zeigte die Oberfläche 20 Token im gemeinsamen Topf. Sitz und Hand-ID blieben gleich. |
| Vier geschlossene Spielerbrowser | Der Server verteilte nach Ablauf der echten 15-Sekunden-Frist vier Hände mit insgesamt 52 verschiedenen Karten. Er wartete anschließend die echten Sortier- und vier Aufdeckfristen ab. Die bestehende Abbruchregel verbuchte einmal 20 Token, setzte den Topf auf 0 und gab alle Sitze frei. Jedes Konto blieb bei den nach der einmaligen Einsatzbuchung vorhandenen 95 Token. |
| Gleichzeitiges manuelles und automatisches Verteilen | Zwei authentifizierte manuelle Verteilanfragen und ein Aufruf des Workers wurden gleichzeitig an der 15-Sekunden-Grenze gesendet, während der sekündliche Cron-Job aktiv war. Es gab genau eine Verteilrevision, 52 verschiedene Karten und keinen zweiten Einsatz. Die Gebühr der vorherigen Hand blieb bei einer Buchung, für die neu verteilte Hand existierte noch keine Gebührenbuchung. |
| Chat nach Abschluss | Nach erneutem Beitritt konnte ein Spieler eine Chatnachricht und einen Smiley senden. |
| Weitere Regressionen | SQL-Suiten für Aufdeckfristen, Tischfunktionen, Gebühren, Training, Veröffentlichung, Startguthaben, Tischreserve und Lobby bestanden. Der Chromium-Trainingslauf bestand für 3+1, 2+2 und 1+3 mit Wiederverbindung und unveränderten Guthaben. Die Veröffentlichungssuite in Chromium sowie der Produktionsbuild bestanden. Oxlint meldete 69 Warnungen und keine Fehler. |

## Wiederholung

1. `bash tests/lobby/datenbank-regression.sh` führt die SQL-Fälle auf einer eigenen Testdatenbank aus.
2. Für den Langlauf einen separaten lokalen Supabase-Teststack mit allen Migrationen, aktivem `pg_cron`-Job `charwali-fristen`, freiem Basistisch 1-A mit 5 Token und synthetischen Konten verwenden. Den Build mit `VITE_SUPABASE_URL` für diesen Stack erstellen und als lokale Vorschau starten.
3. `CHARWALI_TEST_APP` und `CHARWALI_TEST_API` auf die lokalen HTTP-Endpunkte setzen. `CHARWALI_TEST_DB_CONTAINER` ist der Testcontainer und `CHARWALI_TEST_DB_PORT` bei Bedarf der abweichende PostgreSQL-Port. `CHARWALI_TEST_SERVICE_KEY` ist der Dienstschlüssel des isolierten Teststacks. Mit verfügbarem `playwright-core` und Chromium `node tests/offline-fristen/browser.mjs` starten.

Die Windows-Testdatenbank und die Online-Datenbank wurden nicht verwendet. Es gab keinen Merge mit `main` und kein Deployment.
