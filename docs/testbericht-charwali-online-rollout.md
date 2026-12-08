# Testbericht · CHARWALI-Online-Rollout

Stand 7. Dezember 2026. Anwendungsausgang ist Commit `6773873a755abadcb546f8ccfbc94a4d7b50e0b4`. Der Test nutzte PowerShell 7 auf Linux, PostgreSQL 16 im Docker-Container ohne Netzwerk und Portfreigaben, `wal_level=logical` und echtes pg_cron aus Release v1.6.8. Synthetische Altbestände bildeten fünf ursprüngliche Tische und sechs Guthaben mit insgesamt 470 Token nach.

| Prüfung | Beobachtetes Ergebnis |
| --- | --- |
| Lesender Einstieg und pg_cron | Bestandsprüfung erfolgreich. Die Erstinstallation ohne aktivierte Erweiterung stoppte. Die explizite Cron-Einrichtung war wiederholbar. |
| Später SQL-Fehler | Eine bewusst kollidierende Tabelle brach die Einspielung ab. Frühere DDL-Änderungen, Migrationseinträge und Cronjobs blieben nicht zurück. |
| Datenabweichung während der Migration | Ein synthetisches siebtes Profil ohne Guthaben löste den vorhandenen Startguthaben-Backfill aus. Der vollständige Zeilenvergleich erkannte die neue Guthabenzeile und rollte die Migration zurück. |
| Reguläre Erstinstallation | Genau 31 Versionen eingetragen. Alle sechs vollständigen Guthabenzeilen einschließlich Metadaten und Zeitstempeln stimmten mit dem Ausgangsbestand überein. Alle drei installierten Cronjobs blieben zunächst pausiert. |
| Historische Freigabe | Ein Workerstart vor der Freigabe, ein abweichendes Guthabenfeld bei unverändertem Tokenwert und eine falsche Prüfsumme wurden abgewiesen. Die richtige Prüfsumme archivierte beide Alttische und gab sie frei. Wiederholung änderte den Stand nicht. Die vollständigen Guthabenzeilen waren weiterhin identisch. |
| Datenbank- und API-Rechte | Katalogprüfungen erfolgreich. Eine synthetische authentifizierte Sitzung las genau ihr eigenes Guthaben mit 75 Token und hatte kein direktes Guthaben-Schreibrecht. Gemeinsame Spiel- und Sitzdaten waren lesbar. |
| Realtime-Publikation | PostgreSQL lieferte über `pgoutput` Änderungen für Spielstatus und Sitze unter `supabase_realtime`. Dies prüft die Veröffentlichung in PostgreSQL. Die Übertragung an einen authentifizierten Browser über Supabase Realtime steht auf dem gehosteten Ziel aus. |
| Hintergrundprozesse | Ohne Workerstart meldete die Abnahme fehlende erfolgreiche Läufe. Nach dem Start protokollierte pg_cron erfolgreiche Läufe für Spielfristen, Tischreserve und Kommunikationsbereinigung. Ein ergänzender Lauf bestätigte, dass der Löschjob eine abgelaufene Testnachricht entfernte. Anschließend wurden die drei Jobs pausiert. |

Der Hauptlauf ist mit `bash tests/rollout/datenbank.sh` wiederholbar. Der Runner erwartet einen frischen isolierten Docker-Container namens `charwali-rollout-cron-test` mit der vorinstallierten Erweiterungsdatei von pg_cron, vorgeladenem `pg_cron`, `cron.use_background_workers=on`, `wal_level=logical` und ohne veröffentlichte Ports. PostgreSQL muss intern auf 127.0.0.1 erreichbar sein. Der Runner richtet die künstlichen Daten selbst ein. `CHARWALI_PWSH` kann auf eine abweichende PowerShell-Installation zeigen.

Die bereitgestellte Windows-Sicherung, Windows selbst, die gehostete Data API, der echte Supabase-Realtime-Kanal und der Vercel-Zugriffsschutz konnten hier nicht geprüft werden. Der [Online-Ablauf](charwali-online-rollout.md) enthält dafür die Abnahmeschritte. Die echte Online-Datenbank wurde nicht kontaktiert. Es erfolgte kein Deployment und kein Merge.

## Zusammenhängende Online-Wartung

Der neue Windows-Einstieg wurde mit simulierten Phasen getestet. Der Erfolgspfad führt alle Schritte in Reihenfolge aus, gibt die Prüfsummen an die zuständigen Phasen weiter und fragt das Passwort einmal verdeckt ab. Ein Fehler bei den Migrationen oder bei der Tischprüfung stoppt den Ablauf vor allen Folgephasen. Ohne Wartungsbestätigung startet keine Datenbankphase.

Der separate Integrationstest mit isoliertem PostgreSQL 17 und echtem pg_cron bestand. Er prüfte den lesenden Ausgangsbestand, den Abbruch bei falscher Guthaben- oder Kontenprüfsumme, alle 31 Migrationen, die Prüfsummenfreigabe der Alttische und die drei Hintergrunddienste. Änderungen an einem synthetischen Auth-Konto oder Profil zwischen zwei Phasen wurden erkannt. Nach der Worker-Abnahme waren sechs vollständige Guthabenzeilen mit insgesamt 470 Token, sechs Konten und sechs Profile im Testbestand unverändert. Die zwei neuen Profilspalten kamen leer hinzu.

Es gab keine Zugriffe auf die Online-Datenbank und keinen erneuten Restore der Betreiber-Sicherung. Der Status von Data API und Registrierung wird vom Betreiber im Dashboard bestätigt. Die geschützte Vercel-Preview wurde nicht eingerichtet oder veröffentlicht.
