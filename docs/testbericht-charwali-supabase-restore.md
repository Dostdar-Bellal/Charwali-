# Testbericht · Restore mit lokalem Supabase-Image

Stand 8. Dezember 2026. Getestet mit PowerShell 7 auf Linux und PostgreSQL 17 in Docker. Das isolierte Testimage enthielt die aus dem Supabase-Quellcode gebaute Erweiterung `supabase_vault` und das PostgreSQL-Modul `hstore`. Ein vorhandener Testcontainer lieferte seine Image-ID wie beim Windows-Ablauf. Ein gebrauchsfertiges Supabase-Image des Betreibers und seine echte Sicherung waren hier nicht verfügbar.

| Prüfung | Beobachtung |
| --- | --- |
| Automatische Auswahl | Das Skript verwendete die Image-ID des angegebenen Containers für einen neuen Restore-Container. Der Restore-Container hatte kein Netzwerk, keine Portfreigaben und keine Volumes des Quellcontainers. |
| Erweiterungen | Die Archivliste erkannte `supabase_vault` und `hstore`. Das Archiv ließ sich mit dem Testimage wiederherstellen. Mit dem gewöhnlichen PostgreSQL-Image brach die Vorprüfung wegen fehlendem `supabase_vault` ab. |
| Rollen und Archivinhalt | Der Schema-Probelauf ermittelte fehlende Rollen. Nach dem vollständigen Restore waren der archivierte Tabelleneigentümer, der archivierte SELECT-Grant und die archivierten Tabellendaten vorhanden. |
| Guthaben und TLS | Der Restore bestätigte sechs Guthabenzeilen, 470 Token und fünf Tische. Die anschließende lesende Testverbindung verifizierte das Zertifikat unter `verify-full` und bestätigte die identischen vollständigen Guthabenzeilen. Ein abweichendes Feld führte trotz gleicher Tokensumme zum Abbruch. |
| Fehler und Aufräumen | Nicht vertrauenswürdige CA und defektes Archiv führten zum Abbruch. Die temporären Restore- und Clientcontainer wurden entfernt. |

Der Test ist über `tests/windows-rollout/datenbank.sh` wiederholbar. Für den Vault-Fall muss `CHARWALI_TEST_IMAGE` auf ein PostgreSQL-17-Testimage mit installiertem Vault zeigen und `CHARWALI_TEST_VAULT=1` gesetzt sein. Windows PowerShell 5.1, das konkrete Image des Windows-PCs, das Originalarchiv und der echte Online-Endpunkt wurden hier nicht ausgeführt. Es gab keine Online-Schreibzugriffe und kein Deployment.
