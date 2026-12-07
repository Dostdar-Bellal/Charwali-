# CHARWALI · Wiederherstellung und lesende Online-Prüfung unter Windows

Im Stammverzeichnis des bestehenden Repositorys diesen Befehl in **Windows PowerShell** ausführen. Docker Desktop muss mit Linux-Containern laufen. `<projektreferenz>` ist die 20-stellige Supabase-Projektreferenz.

```powershell
.\scripts\veroeffentlichung\Test-CharwaliWindowsRollout.ps1 -OnlineProjekt '<projektreferenz>'
```

Der Standardpfad ist `$env:USERPROFILE\Charwali-Backup\charwali-online-vor-veroeffentlichung-neu.dump`. Das Skript liest die genaue Image-ID von `supabase_db_Charwali-Online-Test` per Docker Inspect. Der Container kann dabei laufen oder gestoppt sein. Nur sein Image wird wiederverwendet. `pwsh`, `psql` und `pg_restore` müssen unter Windows nicht separat installiert werden. Das Kopieren und Wiederherstellen der Sicherung erfolgt in einem eigens angelegten Container ohne Netzwerk und Portfreigaben. Der Datenordner und die Sicherungskopie liegen in temporären Container-Dateisystemen. Bestehende Container, Docker-Volumes, lokale Supabase-Datenbanken und das Sicherungsoriginal werden nicht verändert. Der Testcontainer wird auch nach einem Fehler entfernt.

Der Restore prüft die Erweiterungsliste des Archivs gegen das lokale Image und meldet fehlende Erweiterungen gesammelt. Er verwendet einen leeren PostgreSQL-Cluster, damit die vorinstallierten Supabase-Anwendungsschemata nicht mit dem Archiv kollidieren. Ein Schema-Probelauf ermittelt fehlende Rollen und legt sie ausschließlich als lokale Rollen ohne Login an. Nur archivierte Event-Trigger-Eigentümer erhalten die von PostgreSQL verlangten Superuser-Rechte. Vor der Rechtevergabe bestätigt das Skript, dass der eigene temporäre Restore-Container netzlos läuft und keine Ports veröffentlicht. Der anschließende Restore verarbeitet das gesamte Archiv einschließlich Eigentümern und Grants mit `--exit-on-error` in einer Transaktion. Weist das Archiv auf nicht verfügbare externe Ressourcen hin, stoppt der Lauf vor der Online-Prüfung. Vault erhält nur einen temporären Testschlüssel. Die verschlüsselten Daten werden wiederhergestellt, ihre Entschlüsselbarkeit mit dem ursprünglichen Schlüssel wird nicht geprüft. Der Test erwartet sechs Guthabenzeilen, 470 Token und fünf ursprüngliche Tische. Nach erfolgreicher Wiederherstellung fragt das Skript das Online-Datenbankpasswort verdeckt ab. Es verwendet TLS mit `verify-full` und vergleicht alle vollständigen, nach ID sortierten Online-Guthabenzeilen mit der wiederhergestellten Sicherung in einer Read-only-Transaktion.

**Wenn die direkte Verbindung aus Docker nicht erreichbar ist**, den Session-Pooler aus dem Supabase-Dashboard auf Port 5432 angeben:

```powershell
.\scripts\veroeffentlichung\Test-CharwaliWindowsRollout.ps1 -OnlineProjekt '<projektreferenz>' -DbHost '<session-pooler-host>'
```

Mit `-TlsCa C:\Pfad\ca.pem` kann eine projektspezifische vertrauenswürdige CA verwendet werden. Ohne diese Option sucht der Client zuerst nach einem CA-Bundle an den üblichen Stellen im Docker-Image. Fehlt es, verwendet er unter Windows die vertrauenswürdigen Stammzertifikate des Benutzers und des Computers und schließt ausdrücklich gesperrte Zertifikate aus. Auf anderen Hosts verwendet er ein vorhandenes System-Bundle. TLS mit `verify-full` und die Hostnamenprüfung bleiben in allen Fällen aktiv. Das Passwort wird weder als Docker-Befehlsargument noch als Umgebungsvariable übergeben. Die temporäre Passwortdatei liegt im Arbeitsspeicher-Dateisystem des Clients und hat den Modus 0600.

Alle Online-Phasen prüfen zuerst die benötigten Clientwerkzeuge und führen eine kurze lesende Verbindungsprüfung durch. Sie prüft DNS-Auflösung, Erreichbarkeit, TLS und Anmeldung, bevor die jeweilige Phase beginnt.

Weitere Optionen:

- `-NurWiederherstellung` führt ausschließlich den netzlosen Restore aus. Dazu ist keine Projektreferenz erforderlich.
- `-Backup '<Dateipfad>'` verwendet eine andere Sicherung.
- `-SupabaseContainer '<Containername>'` liest die Image-ID einer anderen lokalen Supabase-Instanz.
- `-RestoreImage '<Image:Tag>'` wählt ausdrücklich ein bereits lokal vorhandenes PostgreSQL-17-Serverimage. Der Restore lädt keine Images nach. Das Archiv bleibt vollständig.
- `-DockerImage '<Image:Tag>'` setzt ausschließlich das PostgreSQL-Clientimage für die lesende Online-Prüfung. Standard ist `postgres:17`.

Der bestehende [Online-Rollout](charwali-online-rollout.md) unterstützt für spätere, separat freizugebende Phasen ebenfalls `-Docker`. Der Kombinationsbefehl auf dieser Seite führt ausschließlich die Wiederherstellung und die lesende Online-Prüfung aus.
