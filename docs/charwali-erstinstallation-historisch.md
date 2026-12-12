# Historischer Ablauf – nicht für Charwali-Neu verwenden

Der ehemalige Windows-Einstieg ist ersetzt. Diese Anleitung dokumentiert ausschließlich den früheren Ausgangsstand.

# CHARWALI · Geschützter Online-Rollout

Voraussetzung ist ein Online-Altbestand ohne versionierte Migrationen. Erwartet werden sechs Guthabenzeilen, 470 Token und die fünf technischen Tische 1 bis 5. Der Ablauf ist für diesen Ausgangsstand ausgelegt. Er verwendet die 33 per SHA-256 geprüften Migrationen und führt kein Deployment aus.

Für Windows PowerShell ohne lokal installierte PostgreSQL-Werkzeuge siehe [Docker-Wiederherstellung und lesende Online-Prüfung](charwali-windows-rollout.md). Die Phasen unten unterstützen zusätzlich `-Docker` mit einem PostgreSQL-Client im Container. In diesem Modus wird das Passwort verdeckt abgefragt, TLS verwendet das vorhandene CA-Bundle des Images oder den vertrauenswürdigen Zertifikatsspeicher des Hosts. Mit `-TlsCa` lässt sich ein vertrauenswürdiges projektspezifisches Bundle angeben.

## Zusammenhängender Ablauf auf dem Windows-PC

Im aktualisierten Checkout auf `codex/charwali-tischfreigabe` mit laufendem Docker Desktop starten.

```powershell
.\scripts\veroeffentlichung\Start-CharwaliOnlineWartung.ps1
```

Der Befehl verwendet den bestätigten Session-Pooler und das offizielle `prod-ca-2021.crt` auf dem Windows-Desktop. Die geprüfte Sicherung wird am bisherigen Pfad unter dem Benutzerprofil erwartet. Die Pfade können über `-Backup` und `-TlsCa` angepasst werden. Das Passwort wird einmal verdeckt abgefragt. Der Wiederherstellungstest wird nicht wiederholt. Die Sicherung wird bei Schreibphasen auf Lesbarkeit geprüft.

1. Im Dashboard die ausgeschaltete Data API und öffentliche Registrierung kontrollieren. Bestehende Anwendungszugänge und externe Schreiber für die Wartung pausieren. Die App darf während der Abnahme keine Anmeldungen oder Spiele ausführen. Die Plattform-Schalter sind aus der PostgreSQL-Sitzung nicht verifizierbar. Der Ablauf verlangt dafür die lokale Bestätigung `WARTUNG`.
2. Der Ablauf ermittelt vollständige Fingerabdrücke von Guthaben, Konten und Profilen in einer lesenden Transaktion. Er erwartet sechs Guthabenzeilen, 470 Token, fünf ursprüngliche Tische und ein leeres Migrationsledger. Er prüft auf aktive oder ungeklärte gebuchte Hände und die Voraussetzungen für pg_cron und Realtime.
3. Der Ablauf richtet pg_cron ein und vergleicht den aktuellen Datenbestand zu Beginn der atomaren Installation mit der lesenden Vorprüfung. Die 33 per SHA-256 geprüften Migrationen werden nur festgeschrieben, wenn der Datenbestand und die Berechtigungen den Schutzprüfungen entsprechen.
4. Nach der lesenden Prüfung der historischen Tischblockade übergibt der Ablauf die Prüfsumme automatisch. Die Freigabe prüft die archivfähige Signatur und die Prüfsumme unter Sperre erneut. Jede Abweichung stoppt den Ablauf. Anschließend aktiviert er die Hintergrunddienste, wartet auf erfolgreiche Läufe und vergleicht Konten, Profile und Guthaben erneut.
5. Die geschützte Vorschau gemäß den unten stehenden Schritten separat abnehmen. Der Wartungsbefehl schaltet weder Registrierung noch Data API frei und löst kein Deployment aus.

Bei einem Abbruch nach einem erfolgreichen Commit den Gesamtbefehl nicht blind erneut starten. Die letzte erfolgreiche Phase und die aktuellen Datenbankbefunde prüfen und nur die passende Einzelphase ausführen. Bei Abweichungen die Data API geschlossen lassen.

## Vorbereitung

- Den Ablauf zuerst auf einer isolierten Wiederherstellung der Sicherung erproben. Die gemeldete Datei `charwali-online-vor-veroeffentlichung-neu.dump` mit 473788 Bytes war in der Cloud-Arbeitsumgebung nicht verfügbar. Ein lesbares Inhaltsverzeichnis allein ersetzt den Wiederherstellungstest nicht. Den Dump privat halten und vor der Ausführung die Herkunft und Aktualität für das gewählte Supabase-Projekt bestätigen.
- Für den Online-Lauf bestehende Spielsitzungen beenden. Data API und öffentliche Registrierung deaktiviert lassen. Andere Admin-Schreibvorgänge und externe Worker für das Wartungsfenster aussetzen. Supabase Cron muss `pg_cron` bereitstellen. Falls die Erweiterung nicht vorgeladen ist, die verwaltete Cron-Funktion im Supabase-Projekt aktivieren und erneut prüfen. Keine PostgreSQL-Serverkonfiguration auf dem verwalteten Dienst manuell überschreiben.
- PowerShell 7 sowie `psql` und `pg_restore` verwenden. Die direkte Supabase-Adresse oder den **Session-Pooler** auf Port 5432 aus dem Dashboard übernehmen. Für das Passwort die PostgreSQL-Passwortdatei verwenden, unter Windows standardmäßig `%APPDATA%\postgresql\pgpass.conf`. Eine passende vertrauenswürdige CA für TLS-Prüfung in `PGSSLROOTCERT` konfigurieren. Der Online-Lauf erzwingt `verify-full`. Zugangsdaten gehören weder in den Befehl noch ins Repository.
- Die Schreibphasen erst nach Freigabe des Online-Wartungsfensters ausführen. `-Isoliert` ist für eine wegwerfbare Datenbank auf dem eigenen Rechner vorgesehen. Einen lokalen Tunnel zu einem gehosteten Projekt wie eine Online-Verbindung behandeln.

## Vor dem ersten Online-Schreibzugriff unter Windows

Die Bestätigung des Wartungsfensters setzt voraus, dass die Data API und die öffentliche Registrierung im Supabase-Dashboard weiterhin deaktiviert sind. Alle bestehenden Anwendungszugänge während der Arbeiten geschlossen halten und externe Schreibvorgänge aussetzen. Die bestehende Prüffolge für die Sicherung und den vollständigen Online-Guthabenabgleich als letzten lesenden Schritt ausführen.

```powershell
$skript = '.\scripts\veroeffentlichung\Start-CharwaliRollout.ps1'
$ziel = @{
  Docker = $true
  DbHost = '<Session-Pooler-Host>'
  DbPort = 5432
  OnlineProjekt = '<projektreferenz>'
  DbUser = 'postgres.<projektreferenz>'
  TlsCa = (Join-Path ([Environment]::GetFolderPath('Desktop')) 'prod-ca-2021.crt')
  Backup = (Join-Path $env:USERPROFILE 'Charwali-Backup\charwali-online-vor-veroeffentlichung-neu.dump')
  DbPasswort = (Read-Host 'Supabase-Datenbankpasswort' -AsSecureString)
}
Test-Path -LiteralPath $ziel.TlsCa -PathType Leaf
Test-Path -LiteralPath $ziel.Backup -PathType Leaf
```

Beide Dateiprüfungen müssen `True` liefern. Mit dem [Windows-Wiederherstellungsskript](charwali-windows-rollout.md) den lesenden Guthabenabgleich mit `-TlsCa $ziel.TlsCa` und dem Session-Pooler ausführen und dabei `-GuthabenPruefsummeAusgeben` setzen. Für die folgenden Phasen dann die obige Zuordnung `$ziel` beibehalten, damit jede Verbindung dasselbe offizielle CA-Zertifikat und `verify-full` verwendet.

## Einzelphasen für Diagnose und kontrollierte Fortsetzung

Im Checkout des vorgesehenen Branches ausführen. Falls die Zuordnung `$ziel` bereits aus dem Windows-Block gesetzt ist, nur den Aufruf `& $skript @ziel -Phase Pruefen` ausführen und die folgende Beispielkonfiguration überspringen. Für den Session-Pooler zusätzlich `DbUser = 'postgres.<projektreferenz>'` setzen.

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
$guthaben = (Read-Host 'Guthabenpruefsumme aus dem erfolgreichen Sicherungsabgleich').Trim()
& $skript @ziel @wartung -Phase Migrieren -ErwartetesGuthaben $guthaben
& $skript @ziel          -Phase TischPruefen
```

Die Migrationen laufen als eine einzige Transaktion. Dateiliste, Reihenfolge und SHA-256-Prüfsummen werden vor dem ersten SQL-Schreibzugriff der Migrationsphase geprüft. Der Lauf setzt beim ersten SQL-Fehler aus. Die 33 Einträge in `supabase_migrations.schema_migrations`, der vollständige Vergleich von Guthaben, Konten und bisherigen Profilfeldern, die Realtime-Publikation und die pausierten Jobs werden gemeinsam festgeschrieben. Wenn bereits versionierte Einträge existieren, stoppt der Erstinstallationslauf. Er darf nach einer erfolgreichen Installation nicht erneut ausgeführt werden. Bei einem Verbindungsabbruch während des Commits zuerst `Pruefen` ausführen und die Einträge prüfen.

`TischPruefen` liefert die Prüfsumme des konkreten Online-Zustands. Prüfen, ob die beiden technischen Tische und die vier historischen Spieler dem erwarteten Altbestand entsprechen. Die Prüfsumme der lokalen Kopie ist hierfür nicht geeignet. Bei einem abweichenden Zustand bleibt die API geschlossen und es erfolgt keine Freigabe. Mit bestätigtem Befund:

```powershell
$pruefsumme = (Read-Host '64-stellige Pruefsumme des geprueften Online-Altstands').Trim()
& $skript @ziel @wartung -Phase TischFreigeben -Freigabe $pruefsumme
& $skript @ziel @wartung -Phase WorkerStart
& $skript @ziel          -Phase Abnahme
```

Nach der Freigabe enthält das Archiv die alten Zustände und den Befund zu ungeklärten Einsätzen. Guthabenzeilen, Konten und Profile werden bis einschließlich der Worker-Abnahme per Fingerabdruck kontrolliert. Die neuen Profilspalten für Land und Foto müssen bei der Migration leer hinzukommen. Bei einer Abweichung bricht die jeweilige Phase ab. Historische Einsätze werden weder erstattet noch erneut gebucht. `Abnahme` prüft die ausgewählten API-Rechte und die Datenbankseite der Realtime-Konfiguration. Jeder der drei Cronjobs muss seit `WorkerStart` erfolgreich gelaufen sein. Bei Bedarf kann die Beobachtungsfrist mit `-WarteSekunden` erhöht werden. Supabase Cron im Dashboard auf weitere Jobs mit CHARWALI-Namen prüfen, weil Job-Sichtbarkeit von der ausführenden Rolle abhängen kann.

## Erst danach die geschützte Preview abnehmen

1. Im vorgesehenen Vercel-Projekt Deployment Protection für die tatsächliche Preview-URL einschalten und den Zugang auf den Testkreis beschränken. Die automatische Veröffentlichung des Branches bleibt in `vercel.json` deaktiviert. Die Preview aus dem freigegebenen Commit nach gesonderter Deployment-Freigabe erstellen. Keine öffentliche Produktionsdomain zuordnen. In einem frischen privaten Browserfenster prüfen, dass Startseite, statischer Asset-Pfad und direkte Unterseite geschützt sind.
2. In Vercel nur `VITE_SUPABASE_URL` und den öffentlichen `VITE_SUPABASE_PUBLISHABLE_KEY` des vorgesehenen Projekts als technische Datenbankkonfiguration der Preview setzen. Service-Role-Key und Datenbankzugang bleiben außerhalb des Frontends. In Supabase Passwort-Wiederherstellung und Redirect-Liste auf die erlaubte URL abstimmen. Öffentliche und anonyme Registrierung bleiben deaktiviert. Kommerzielle Werbung und kostenpflichtige Token bleiben gesperrt.
3. Die Data API erst für die geschlossene Browserabnahme freigeben. CHARWALI braucht die RPCs und Tabellen aus `public`. Interne Schemata wie `charwali_rollout`, `auth` und `cron` dürfen nicht über PostgREST exponiert werden. Vercels Zugriffsschutz schützt die Preview, während Supabase die direkten API-Aufrufe separat über Rollen, RLS und RPC-Prüfungen absichert.
4. Eine öffentliche Registrierung direkt am Auth-Endpunkt prüfen, ohne dass ein Konto entsteht. Mit bestehenden Testkonten Anmeldung, eigenen Kontostand, gesperrte Fremddaten und Tischbeitritt prüfen. Mit zwei getrennten Sitzungen sicherstellen, dass tatsächlich `postgres_changes`-Ereignisse für Tischstatus und Sitzbelegung empfangen werden. Der Lade-Polling-Fallback kann einen defekten Realtime-Kanal sonst verdecken. Anschließend eine vollständige Hand mit vier Testkonten und erwarteten Einsatz-, Gewinn- und Gebührenbuchungen abnehmen.

## Anhalten und Rückfall

Bei einem Fehler im Wartungsfenster Data API geschlossen lassen und keine späteren Schritte ausführen. `-Phase WorkerStop -WartungsfensterBestaetigt` pausiert die drei geprüften Jobs. Bereits gestartete Läufe einzeln im Dashboard auslaufen lassen und erst danach Diagnose oder Datenabgleich durchführen. Eine fehlgeschlagene atomare Migration setzt keine manuelle Rückmigration voraus. Nach erfolgreichem Commit zuerst auf einer isolierten Kopie prüfen, welche Daten sich seit dem Commit verändert haben. Eine vorhandene Sicherung erst nach eigener Freigabe und Klärung zwischenzeitlicher Buchungen zurückspielen. Eine betroffene Preview kann unabhängig davon gesperrt oder zurückgenommen werden.

## Ergänzung für 2026-12-13-v2

Nur nach ausdrücklicher Freigabe im Wartungsfenster starten. Das Windows-Skript Start-CharwaliOnlineWartung.ps1 setzt das bisherige geprüfte Archiv voraus. Es erzeugt vor Cron und Migration ein weiteres pg_dump-Archiv charwali-v2-<UUID>.dump im gleichen geschützten Verzeichnis. Speicherplatz auf dem Host und im Docker-tmpfs einplanen. Der Client muss die Datenbank vollständig lesen können. pg_restore liest das Archiv vollständig, SHA-256 vergleicht die Kopie. Bei Fehler abbrechen und die alte Sicherung behalten. Ein Datenbankdump enthält keine externen Storage-Objekte, globalen Rollen oder Dashboard-Einstellungen. Bei Wiederherstellung den ursprünglichen PostgREST-Hook berücksichtigen.

Der Erstlauf installiert die Kontomigration 202612110001 und anschließend 202612120001 innerhalb derselben Transaktion. Bei bereits befülltem Migrationsledger bleibt der Erstlauf gesperrt. Auf einem System mit den ersten 32 Migrationen ist nur die neue 33. Migration erforderlich. Frühere Nachweise bleiben v1 zugeordnet. Vor Wiederöffnung muss das Frontend v2 verwenden.

Lokale Prüfung mit PostgreSQL in Memory über @electric-sql/pglite 0.6.3 und den Konto-Testfixtures in tests/veroeffentlichung/konto-v2.mjs. Die Browserprüfungen rechtstexte.mjs und konto-browser.mjs verwenden playwright-core und Chromium mit lokalem Vite-Build auf 127.0.0.1:4173, Test-API 127.0.0.1:54321 und simulierten Antworten. Keine produktiven Zugangsdaten verwenden.
