# CHARWALI · Wiederherstellung und lesende Online-Prüfung unter Windows

Im Stammverzeichnis des bestehenden Repositorys diesen Befehl in **Windows PowerShell** ausführen. Docker Desktop muss mit Linux-Containern laufen. `<projektreferenz>` ist die 20-stellige Supabase-Projektreferenz.

```powershell
.\scripts\veroeffentlichung\Test-CharwaliWindowsRollout.ps1 -OnlineProjekt '<projektreferenz>'
```

Der Standardpfad ist `$env:USERPROFILE\Charwali-Backup\charwali-online-vor-veroeffentlichung-neu.dump`. Das Skript verwendet standardmäßig das Docker-Image `postgres:17`. `pwsh`, `psql` und `pg_restore` müssen unter Windows nicht separat installiert werden. Das Kopieren und Wiederherstellen der Sicherung erfolgt in einem eigens angelegten Container ohne Netzwerk und Portfreigaben. Der Datenordner und die Sicherungskopie liegen in temporären Container-Dateisystemen. Bestehende Docker-Volumes, lokale Supabase-Datenbanken und das Sicherungsoriginal werden nicht verändert. Der Testcontainer wird auch nach einem Fehler entfernt.

Der Restore prüft das gesamte Archiv mit `--exit-on-error` in einer Transaktion. Eigentümer, Grants und Tablespaces werden für den isolierten Test nicht übernommen. Die Prüfungen der Online-Rechte bleiben Teil des bestehenden Rollout-Skripts. Der Test erwartet sechs Guthabenzeilen, 470 Token und fünf ursprüngliche Tische. Nach erfolgreicher Wiederherstellung fragt das Skript das Online-Datenbankpasswort verdeckt ab. Es verwendet TLS mit `verify-full` und vergleicht alle vollständigen, nach ID sortierten Online-Guthabenzeilen mit der wiederhergestellten Sicherung in einer Read-only-Transaktion.

**Wenn die direkte Verbindung aus Docker nicht erreichbar ist**, den Session-Pooler aus dem Supabase-Dashboard auf Port 5432 angeben:

```powershell
.\scripts\veroeffentlichung\Test-CharwaliWindowsRollout.ps1 -OnlineProjekt '<projektreferenz>' -DbHost '<session-pooler-host>'
```

Mit `-TlsCa C:\Pfad\ca.pem` kann eine projektspezifische vertrauenswürdige CA verwendet werden. Sonst verwendet der Client den CA-Speicher seines Docker-Images. Die Hostnamenprüfung bleibt in beiden Fällen aktiv. Das Passwort wird weder als Docker-Befehlsargument noch als Umgebungsvariable übergeben. Die temporäre Passwortdatei liegt im Arbeitsspeicher-Dateisystem des Clients und hat den Modus 0600.

Weitere Optionen:

- `-NurWiederherstellung` führt ausschließlich den netzlosen Restore aus. Dazu ist keine Projektreferenz erforderlich.
- `-Backup '<Dateipfad>'` verwendet eine andere Sicherung.
- `-RestoreImage '<Image:Tag>'` wählt ein verfügbares **PostgreSQL-17-Serverimage**, falls das Archiv Supabase-spezifische Erweiterungen erfordert. Es muss einen mit dem offiziellen PostgreSQL-Image kompatiblen Entrypoint haben. Wenn eine Erweiterung oder Rolle fehlt, stoppt der Restore vor jeder Online-Verbindung. Archivbestandteile werden nicht übersprungen.
- `-DockerImage '<Image:Tag>'` setzt das PostgreSQL-Clientimage. Ohne `-RestoreImage` verwendet der Restore dasselbe Image.

Der bestehende [Online-Rollout](charwali-online-rollout.md) unterstützt für spätere, separat freizugebende Phasen ebenfalls `-Docker`. Der Kombinationsbefehl auf dieser Seite führt ausschließlich die Wiederherstellung und die lesende Online-Prüfung aus.
