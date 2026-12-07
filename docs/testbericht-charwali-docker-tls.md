# Testbericht · TLS des CHARWALI-Docker-Clients

Stand 8. Dezember 2026. Getestet mit PowerShell 7 auf Linux und PostgreSQL 17 in Docker. Die verwendeten Supabase-förmigen Testnamen waren ausschließlich im internen Docker-Testnetz erreichbar. Es gab keine Verbindung zum echten Projekt.

| Prüfung | Beobachtung |
| --- | --- |
| Standardpfad fehlt | Das Test-Image hatte am üblichen Pfad kein CA-Bundle. Der Client fand ein Bundle an einem alternativen Systempfad und bestand die lesende Prüfung mit dem Session-Pooler-Hostnamen und dem projektspezifischen Benutzernamen. |
| Kein Bundle im Image | Der Client verwendete das System-Bundle des Linux-Hosts. Die private Test-CA war darin nicht enthalten. Die Verbindung scheiterte bei der Zertifikatsprüfung. |
| Hostnamenprüfung | Ein Server mit vertrauenswürdig signiertem Zertifikat wurde beim Zugriff unter einem abweichenden Hostnamen abgewiesen. |
| Explizite Test-CA | Die Prüfung per `-TlsCa` bestand unter dem korrekten Hostnamen. Die vollständigen Guthabendatensätze der Sicherung und der Testdatenbank waren identisch. |
| Restore-Regression | Das vollständige Archiv mit Vault, weiteren Erweiterungen, sechs Event-Triggern samt Eigentümern und archivierten Grants wurde wiederhergestellt. Die sechs Guthabenzeilen mit insgesamt 470 Token blieben identisch. Ein abweichendes Feld wurde wie bisher erkannt. |

Die Werkzeug-, CA- und lesende Verbindungsprüfung ist gemeinsam vor der Ausführung aller Online-Phasen eingebunden. Schreibende Phasen wurden in diesem Test nicht ausgeführt. Der Windows-Stammzertifikatsspeicher, das Originalarchiv und der echte Supabase-Session-Pooler konnten hier nicht live getestet werden. Kein Deployment.
