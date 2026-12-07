# Testbericht · CHARWALI-Altblockaden

Stand 7. Dezember 2026. Getestet wurde die einmalige Wartung auf dem Branch `codex/charwali-tischfreigabe`, ausgehend von Commit `4a94fa29bd63e2c77e314e778bce20e068fb3bc5`. Die 31 versionierten Migrationen und das frühere Wartungsskript bleiben erhalten. Die Freigabe ist ein eigener, manuell auszuführender Wartungsvorgang.

## Eingrenzung und Schutz

Die Umsetzung übernimmt die bekannte historische Signatur des früheren Skripts für die technischen Tischnummern 1 und 2 und prüft zusätzlich die jetzt beschriebene Sitzbelegung. Genau einer der Tische muss die vier historischen Spieler auf nicht bereiten, inaktiven Sitzen enthalten. Eine laufende Hand, Buchungsmarker, Karten, Einladungen, offene Ersatzvorgänge oder andere Abweichungen führen zum Abbruch. Die Zuordnung zu den sichtbaren Lobby-Bezeichnungen wird nicht für die Auswahl verwendet. Durch eine Freigabe anhand der Prüfsumme kann ein Zustand, der sich seit der Prüfung geändert hat, nicht versehentlich ersetzt werden.

Archiv und Freigabe erfolgen in einer Transaktion. Das Archiv enthält die vollständigen Tisch-, Sitz- und Spielzeilen sowie den Befund zur fehlenden historischen Einsatzgrundlage. Die Migration berührt keine Auth-Benutzer, Profile, Gebührenbuchungen oder Guthaben. Der exakte zeilen- und spaltenweise Vergleich aller Guthaben innerhalb der Transaktion erzwingt einen Rollback bei jeder Abweichung. Weitere Tische und gültige Hände werden von der Wartung nicht bearbeitet.

## Tatsächliche Ergebnisse

| Test | Ergebnis |
| --- | --- |
| `bash tests/altblockaden/datenbank.sh` | Bestanden mit isoliertem PostgreSQL 16 und allen 31 Migrationen. Der Beitritt zu einem freien Tisch wurde vor der Wartung wegen der historischen Fremdbelegung abgelehnt. Die Wartung archivierte beide Originalzustände und machte beide Tische spielbereit. |
| Abgrenzung, Archiv und Sperren | Bestanden. Zeitgleicher Schreibzugriff, veraltete Prüfsumme, gültige Hand-ID und ein privater Altkartendatensatz führten zum Abbruch. Ein gültiges anderes Spiel und Reservetische blieben zeilengleich. Beide archivierten Spiel- und Sitzbestände entsprachen dem Original. Die API-Rollen hatten keinen Zugriff auf das Archiv. Die Wiederholung räumte einen nachträglich neu belegten Sitz nicht. |
| Bestandsvergleich | Bestanden. Sechs synthetische Guthaben in der genannten Verteilung und mit zusätzlich markierten Datensätzen ergaben 470 Token. Vollständiger Vergleich vor und nach der Freigabe ergab 0 Abweichungen und 0 neue Konten. Auth-Zeilen, Profile, Gebühren und sonstige Tische, Sitze und Spiele wurden im Test ebenfalls vollständig verglichen. |
| Spielfluss nach der Freigabe | Bestanden im SQL-Integrationstest. Alle vier Testkonten konnten beitreten. Kartengeber, 52 eindeutige ausgeteilte Karten, Sortieren, 16 Aufdeckaktionen in vier Runden, vier Buchungen, 20 Token Einsatz, 19 Token Auszahlung und 1 Token Gesamtgebühr wurden geprüft. Auch Fortsetzung nach vier Zustimmungen, Verlassen zur Lobby und Wiederbeitritt wurden geprüft. Der Test überspringt rein optische Pausen durch lokale Testzeitpunkte und rollt alle Testbuchungen zurück. |
| `bash tests/api-rechte/datenbank.sh` | Bestanden. Direkte Änderungen eigener und fremder Guthaben sowie Zugriffe auf fremde Karten bleiben gesperrt. Die gemeinsamen Tischdaten bleiben lesbar. |
| Produktions-Build | Vite erfolgreich mit lokaler Auth/API-Konfiguration. Der Build meldet die bestehende Größenwarnung für ein Bundle. |
| Browser-Oberfläche | `tests/veroeffentlichung/browser.mjs` bestanden mit Chromium und simulierten API-Antworten. Geprüft wurden Lobby und Tischauswahl, Desktop-, Tablet- und Smartphone-Formate, Kommunikation, Feedback, Verwaltung und deaktivierte kommerzielle Funktionen. |
| Vier reale Browsersitzungen | `node tests/gebuehren/vier-browser.mjs --normale-hand` bestanden mit lokalem GoTrue und PostgREST. Vier Anmeldungen, Ziehen des Gebers, Austeilen, Sortieren, vier Runden und vier Gebührenbuchungen wurden geprüft. Je Runde wurden bei 20 Token Einsatz pro Spieler 20 Token brutto, 1 Token Gebühr und 19 Token netto verbucht. Ein Spieler kehrte über „Neues Spiel – Lobby“ zurück und betrat denselben Tisch erneut. |
| Grenzen des Browserlaufs | Der zusätzliche Vierling-Durchlauf brach beim Karten-Drag-and-drop der zweiten Hand mit einem Timeout ab. „Weiter spielen“ wurde im SQL-Integrationstest vollständig geprüft. Der Browserstack nutzte den Abruf über PostgREST ohne Supabase Realtime und ohne echten Produktions-Cron. |
| Registrierungsschutz | GoTrue v2.184.0 verweigerte in der isolierten Testumgebung eine öffentliche Registrierung direkt am Auth-Endpunkt mit `signup_disabled`. Für den späteren gehosteten Test muss diese Einstellung separat aktiviert und geprüft werden. |

Die echte Online-Datenbank und die lokale Kopie des Betreibers wurden nicht verwendet. Eine Live-Prüfung der Vercel-Deployment-Protection, des Supabase-Realtime-Kanals und der gehosteten Worker steht bis zur gesonderten Freigabe aus. Die [Anleitung zur geschützten Testphase](geschuetzte-charwali-testphase.md) enthält den lokalen PowerShell-Ablauf, die Reihenfolge der Freigabe und den Rückfallplan.
