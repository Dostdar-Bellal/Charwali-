# Testbericht · CHARWALI-Windows-Rollout

Getestet am 7. Dezember 2026 mit PostgreSQL 17 in Docker und PowerShell 7 auf Linux. Das Skript verwendet Syntax und APIs von Windows PowerShell 5.1. Die Tests liefen ohne lokal installierte PostgreSQL-Clients. Das synthetische Archiv enthielt sechs vollständige Guthabenzeilen mit insgesamt 470 Token und fünf Tische.

| Prüfung | Ergebnis |
| --- | --- |
| Netzloser Restore | PostgreSQL 17 stellte das Archiv einschließlich eines Dateipfads mit Leerzeichen in einer neu angelegten Datenbank wieder her. Alle erwarteten Bestandsmerkmale stimmten. |
| Kombinationslauf | Restore, anschließend echte TLS-Verbindung mit `verify-full` und Test-CA zu einem PostgreSQL-Server im internen Docker-Testnetz. Das Passwort mit Doppelpunkt und Backslash funktionierte. Die lesende Transaktion bestätigte die identischen vollständigen Guthabenzeilen. |
| Defektes Archiv | Der Aufruf brach vor der Online-Prüfung bei `pg_restore` ab. |
| Nicht vertrauenswürdiges Zertifikat | Der TLS-Verbindungsaufbau scheiterte ohne die erforderliche CA. |
| Abweichendes Guthabenfeld | Ein verändertes Zusatzfeld wurde trotz identischer Kontenzahl und Tokensumme erkannt. Die Prüfung brach ab. |
| Aufräumen | Nach erfolgreichen und fehlgeschlagenen Aufrufen waren keine temporären Restore- oder Clientcontainer übrig. |

Reproduktion mit `bash tests/windows-rollout/datenbank.sh`. Das Testsetup benötigt Docker, OpenSSL und PowerShell im Testexecutor. Für den Windows-Aufruf selbst genügt das vorhandene Windows PowerShell mit Docker Desktop.

Windows PowerShell 5.1, die echte Windows-Sicherung und der gehostete Supabase-Endpunkt waren hier nicht verfügbar. Ob die Sicherung zusätzliche Supabase-Erweiterungen benötigt, stellt der lokale Restore-Lauf fest. Die Online-Datenbank wurde nicht kontaktiert. Es erfolgte kein Deployment und kein Merge.
