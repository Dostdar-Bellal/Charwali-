# CHARWALI · Geschützter Online-Rollout

Ausgangsstand ist `6773873a755abadcb546f8ccfbc94a4d7b50e0b4` mit einem Online-Altbestand ohne versionierte Migrationen. Erwartet werden sechs Guthabenzeilen, 470 Token und die fünf technischen Tische 1 bis 5. Der Ablauf ist für diesen Ausgangsstand ausgelegt. Er verwendet die 31 unveränderten Migrationen und führt kein Deployment aus.

Für Windows PowerShell ohne lokal installierte PostgreSQL-Werkzeuge siehe [Docker-Wiederherstellung und lesende Online-Prüfung](charwali-windows-rollout.md). Die Phasen unten unterstützen zusätzlich `-Docker` mit einem PostgreSQL-Client im Container. In diesem Modus wird das Passwort verdeckt abgefragt, TLS verwendet das vorhandene CA-Bundle des Images oder den vertrauenswürdigen Zertifikatsspeicher des Hosts. Mit `-TlsCa` lässt sich ein vertrauenswürdiges projektspezifisches Bundle angeben.

## Vorbereitung

- Den Ablauf zuerst auf einer isolierten Wiederherstellung der Sicherung erproben. Die gemeldete Datei `charwali-online-vor-veroeffentlichung-neu.dump` mit 473788 Bytes war in der Cloud-Arbeitsumgebung nicht verfügbar. Ein lesbares Inhaltsverzeichnis allein ersetzt den Wiederherstellungstest nicht. Den Dump privat halten und vor der Ausführung die Herkunft und Aktualität für das gewählte Supabase-Projekt bestätigen.
- Für den Online-Lauf bestehende Spielsitzungen beenden. Data API und öffentliche Registrierung deaktiviert lassen. Andere Admin-Schreibvorgänge und externe Worker für das Wartungsfenster aussetzen. Supabase Cron muss `pg_cron` bereitstellen. Falls die Erweiterung nicht vorgeladen ist, die verwaltete Cron-Funktion im Supabase-Projekt aktivieren und erneut prüfen. Keine PostgreSQL-Serverkonfiguration auf dem verwalteten Dienst manuell überschreiben.
- PowerShell 7 sowie `psql` und `pg_restore` verwenden. Die direkte Supabase-Adresse oder den **Session-Pooler** auf Port 5432 aus dem Dashboard übernehmen. Für das Passwort die PostgreSQL-Passwortdatei verwenden, unter Windows standardmäßig `%APPDATA%\postgresql\pgpass.conf`. Eine passende vertrauenswürdige CA für TLS-Prüfung in `PGSSLROOTCERT` konfigurieren. Der Online-Lauf erzwingt `verify-full`. Zugangsdaten gehören weder in den Befehl noch ins Repository.
- Die Schreibphasen erst nach Freigabe des Online-Wartungsfensters ausführen. `-Isoliert` ist für eine wegwerfbare Datenbank auf dem eigenen Rechner vorgesehen. Einen lokalen Tunnel zu einem gehosteten Projekt wie eine Online-Verbindung behandeln.

## PowerShell-Ablauf

Im Checkout des vorgesehenen Branches ausführen. Die Host-Beispiele und die Projektreferenz ersetzen. Für den Session-Pooler zusätzlich `DbUser = 'postgres.<projektreferenz>'` setzen.

```powershell
$skript = '.\scripts\veroeffentlichung\Start-CharwaliRollout.ps1'
$ziel = @{
  DbHost = 'db.<projektreferenz>.supabase.co'
  OnlineProjekt = '<projektreferenz>'
  Backup = (Join-Path $env:USERPROFILE 'Charwali-Backup\charwali-online-vor-veroeffentlichung-neu.dump')
}
& $skript @ziel -Phase Pruefen
```

Der erste Aufruf liest nur. Projektzuordnung, 0 Migrationen, sechs Guthaben, 470 Token, fünf Tische, `wal_level=logical` und die Realtime-Publikation kontrollieren. Danach in der Ausgabe jedes Schritts prüfen, dass er erfolgreich beendet wurde. Ein geworfener Fehler beendet den jeweiligen Aufruf. In der folgenden Sequenz stoppt außerdem `ErrorActionPreference=Stop` den Block beim ersten Fehler.

```powershell
$ErrorActionPreference = 'Stop'
$wartung = @{ WartungsfensterBestaetigt = $true }
& $skript @ziel @wartung -Phase CronEinrichten
& $skript @ziel @wartung -Phase Migrieren
& $skript @ziel          -Phase TischPruefen
```

Die Migrationen laufen als eine einzige Transaktion. Dateiliste, Reihenfolge und SHA-256-Prüfsummen werden vor dem ersten SQL-Schreibzugriff der Migrationsphase geprüft. Der Lauf setzt beim ersten SQL-Fehler aus. Die 31 Einträge in `supabase_migrations.schema_migrations`, der vollständige Guthabenvergleich, die Realtime-Publikation und die pausierten Jobs werden gemeinsam festgeschrieben. Wenn bereits versionierte Einträge existieren, stoppt der Erstinstallationslauf. Er darf nach einer erfolgreichen Installation nicht erneut ausgeführt werden. Bei einem Verbindungsabbruch während des Commits zuerst `Pruefen` ausführen und die Einträge prüfen.

`TischPruefen` liefert die Prüfsumme des konkreten Online-Zustands. Prüfen, ob die beiden technischen Tische und die vier historischen Spieler dem erwarteten Altbestand entsprechen. Die Prüfsumme der lokalen Kopie ist hierfür nicht geeignet. Bei einem abweichenden Zustand bleibt die API geschlossen und es erfolgt keine Freigabe. Mit bestätigtem Befund:

```powershell
$pruefsumme = (Read-Host '64-stellige Pruefsumme des geprueften Online-Altstands').Trim()
& $skript @ziel @wartung -Phase TischFreigeben -Freigabe $pruefsumme
& $skript @ziel @wartung -Phase WorkerStart
& $skript @ziel          -Phase Abnahme
```

Nach der Freigabe enthält das Archiv die alten Zustände und den Befund zu ungeklärten Einsätzen. Die Guthabenzeilen werden innerhalb der Migration vollständig verglichen und bis zum Workerstart zusätzlich per Fingerabdruck kontrolliert. Historische Einsätze werden weder erstattet noch erneut gebucht. `Abnahme` prüft die ausgewählten API-Rechte und die Datenbankseite der Realtime-Konfiguration. Jeder der drei Cronjobs muss seit `WorkerStart` erfolgreich gelaufen sein. Bei Bedarf kann die Beobachtungsfrist mit `-WarteSekunden` erhöht werden. Supabase Cron im Dashboard auf weitere Jobs mit CHARWALI-Namen prüfen, weil Job-Sichtbarkeit von der ausführenden Rolle abhängen kann.

## Erst danach die geschützte Preview abnehmen

1. Im vorgesehenen Vercel-Projekt Deployment Protection für die tatsächliche Preview-URL einschalten und den Zugang auf den Testkreis beschränken. Die automatische Veröffentlichung des Branches bleibt in `vercel.json` deaktiviert. Die Preview aus dem freigegebenen Commit nach gesonderter Deployment-Freigabe erstellen. Keine öffentliche Produktionsdomain zuordnen. In einem frischen privaten Browserfenster prüfen, dass Startseite, statischer Asset-Pfad und direkte Unterseite geschützt sind.
2. In Vercel nur `VITE_SUPABASE_URL` und den öffentlichen `VITE_SUPABASE_PUBLISHABLE_KEY` des vorgesehenen Projekts als technische Datenbankkonfiguration der Preview setzen. Service-Role-Key und Datenbankzugang bleiben außerhalb des Frontends. In Supabase Passwort-Wiederherstellung und Redirect-Liste auf die erlaubte URL abstimmen. Öffentliche und anonyme Registrierung bleiben deaktiviert. Kommerzielle Werbung und kostenpflichtige Token bleiben gesperrt.
3. Die Data API erst für die geschlossene Browserabnahme freigeben. CHARWALI braucht die RPCs und Tabellen aus `public`. Interne Schemata wie `charwali_rollout`, `auth` und `cron` dürfen nicht über PostgREST exponiert werden. Vercels Zugriffsschutz schützt die Preview, während Supabase die direkten API-Aufrufe separat über Rollen, RLS und RPC-Prüfungen absichert.
4. Eine öffentliche Registrierung direkt am Auth-Endpunkt prüfen, ohne dass ein Konto entsteht. Mit bestehenden Testkonten Anmeldung, eigenen Kontostand, gesperrte Fremddaten und Tischbeitritt prüfen. Mit zwei getrennten Sitzungen sicherstellen, dass tatsächlich `postgres_changes`-Ereignisse für Tischstatus und Sitzbelegung empfangen werden. Der Lade-Polling-Fallback kann einen defekten Realtime-Kanal sonst verdecken. Anschließend eine vollständige Hand mit vier Testkonten und erwarteten Einsatz-, Gewinn- und Gebührenbuchungen abnehmen.

## Anhalten und Rückfall

Bei einem Fehler im Wartungsfenster Data API geschlossen lassen und keine späteren Schritte ausführen. `-Phase WorkerStop -WartungsfensterBestaetigt` pausiert die drei geprüften Jobs. Bereits gestartete Läufe einzeln im Dashboard auslaufen lassen und erst danach Diagnose oder Datenabgleich durchführen. Eine fehlgeschlagene atomare Migration setzt keine manuelle Rückmigration voraus. Nach erfolgreichem Commit zuerst auf einer isolierten Kopie prüfen, welche Daten sich seit dem Commit verändert haben. Eine vorhandene Sicherung erst nach eigener Freigabe und Klärung zwischenzeitlicher Buchungen zurückspielen. Eine betroffene Preview kann unabhängig davon gesperrt oder zurückgenommen werden.
