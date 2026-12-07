# CHARWALI · Geschützte Internet-Testphase

Stand 7. Dezember 2026. Diese Anleitung setzt eine gesonderte Freigabe für jeden Online-Eingriff voraus. Die Testphase verwendet bestehende Spielerkonten. Der Branch bleibt für automatische Vercel-Deployments gesperrt.

## Zuerst lokal prüfen und freigeben

Im Repository unter PowerShell arbeiten. `psql` und `pg_dump` müssen zur lokalen PostgreSQL-Version passen. Host und Port beziehen sich **ausschließlich auf die lokale Kopie**. Der Standardport einer lokalen Supabase-CLI-Datenbank ist 54322. Bei eigener Konfiguration den Port und gegebenenfalls den lokalen Datenbanknamen anpassen. Das Passwort über die lokale Passwortdatei oder interaktive Abfrage eingeben.

1. Lokale Spielbrowser schließen und nach dem letzten Lebenszeichen mindestens 60 Sekunden warten. Einen privaten, gesicherten Ordner außerhalb des Repositorys für die Sicherung verwenden. Die Prüfsumme erscheint nur, wenn beide technischen Alttische die geprüfte historische Signatur erfüllen.

   ```powershell
   git switch codex/charwali-tischfreigabe
   if ($LASTEXITCODE -ne 0) { throw 'Branchwechsel fehlgeschlagen' }
   git pull --ff-only origin codex/charwali-tischfreigabe
   if ($LASTEXITCODE -ne 0) { throw 'Aktualisierung fehlgeschlagen' }
   $db = @('-h','127.0.0.1','-p','54322','-U','postgres','-d','postgres')
   $sql = 'supabase/wartung/202612070003_charwali_altblockaden_freigeben.sql'
   $ordner = Read-Host 'Absoluter Pfad zu einem bestehenden privaten Sicherungsordner'
   if (-not (Test-Path -LiteralPath $ordner -PathType Container)) { throw 'Sicherungsordner fehlt' }
   $backup = Join-Path $ordner ("charwali-vor-freigabe-{0}.dump" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
   pg_dump @db -Fc -f $backup
   if ($LASTEXITCODE -ne 0) { throw 'Sicherung fehlgeschlagen' }
   pg_restore -l $backup | Out-Null
   if ($LASTEXITCODE -ne 0) { throw 'Sicherungsarchiv kann nicht gelesen werden' }
   psql @db -X -f $sql
   if ($LASTEXITCODE -ne 0) { throw 'Prüfung fehlgeschlagen. Keine Freigabe ausführen.' }
   ```

2. Die im Prüflauf ausgegebenen Tische, Einsätze, Phasen und Spieler kontrollieren. Für den geprüften Zustand gilt technischer Tisch 1 mit Einsatz 5 und `neuerGeber` sowie technischer Tisch 2 mit Einsatz 10 und `runde`. Genau einer enthält alle vier historischen Spieler, der andere vier freie Plätze. Die Lobby-Namen können abweichen. Die Freigabe erst danach mit der ausgegebenen Prüfsumme starten.

   ```powershell
   $pruefsumme = (Read-Host '64-stellige Prüfsumme der lokalen Prüfung').Trim()
   if ($pruefsumme -cnotmatch '^[a-f0-9]{64}$') { throw 'Ungültige Prüfsumme' }
   psql @db -X -v "freigabe=$pruefsumme" -f $sql
   if ($LASTEXITCODE -ne 0) { throw 'Freigabe abgebrochen. Ausgabe prüfen.' }
   npm ci
   if ($LASTEXITCODE -ne 0) { throw 'npm ci fehlgeschlagen' }
   npm run build
   if ($LASTEXITCODE -ne 0) { throw 'Build fehlgeschlagen' }
   npm run dev
   ```

   Vite verwendet die bereits vorhandenen lokalen Supabase-Einstellungen. Nach erfolgreicher Ausführung mit identischer Prüfsumme führt eine Wiederholung keine zweite Freigabe durch. Fehlt die Prüfsumme oder weichen Phase, Sitzhistorie, Kartenzustand oder Buchungsmarker ab, den Abbruchbefund sichern und die Zustände überprüfen. Eine abweichende Hand darf nicht über eine Lockerung der Prüfungen entfernt werden.

3. Danach den ersten lokalen Test mit den vier bestehenden Spielern durchführen. Vor dem ersten echten Spieleinsatz die Guthaben prüfen. Der Ausgangsbestand umfasst die sechs angegebenen Konten und 470 Token. Das Skript hat bereits alle Spalten jeder Guthabenzeile innerhalb der Transaktion verglichen. Jede anschließende fachliche Abbuchung im Testspiel muss vom unveränderten Stand unmittelbar nach der Freigabe getrennt erfasst werden.

## Reihenfolge nach Freigabe für den Online-Test

1. **Zugang beschränken und Bestand sichern.** Einen getrennten, zugriffsgeschützten Testkontext der Anwendung und eine genehmigte Supabase-Testumgebung vorsehen. Auth-Benutzer und vorhandenes Passwortverhalten müssen im Restore-Test geprüft sein. Den laufenden Zugang während der Arbeiten geschlossen halten und Eingabeschreibvorgänge sowie Tisch-Worker in einem dokumentierten Wartungsfenster kontrolliert anhalten. Aktive gültige Hände zuerst regulär beenden lassen. Vorherigen Vercel-Stand und die genutzten Konfigurationen erfassen. Datenbank, Auth-Bestand und nötige Konfigurationen sichern. Die Wiederherstellbarkeit auf einer isolierten Datenbank prüfen. Sicherungen können Passwort-Hashes und personenbezogene Daten enthalten und gehören in geschützten Speicher.
2. **Migrationen und Guthaben prüfen.** Die Liste der 31 versionierten Migrationen gegen den tatsächlich installierten Status prüfen. Nur fehlende Migrationen in Dateireihenfolge anwenden und bisherige Migrationen nicht erneut blind einspielen. Das Wartungsskript unter `supabase/wartung` separat behandeln. Es wird nicht automatisch ausgeführt. Vor der Datenbankarbeit und danach sämtliche Guthabenzeilen vollständig und nach ID geordnet vergleichen. Tabellen für Benutzer, Profile und Gebühren ebenfalls gegen den Wartungsbeginn abgleichen. Nur bei bestätigtem Altzustand und identischer Prüfsumme die einmalige Wartung ausführen.
3. **Neuregistrierungen serverseitig sperren.** In den Supabase-Auth-Einstellungen des Testprojekts **Allow new users to sign up** deaktivieren. Bei selbst verwaltetem GoTrue gilt `GOTRUE_DISABLE_SIGNUP=true`. Nur für die Testphase erforderliche Provider aktivieren und anonyme Anmeldungen ausgeschaltet lassen. Mit einem frischen, unbenutzten Testwert direkt am Auth-Endpunkt prüfen, dass die Anfrage wegen gesperrter Registrierung abgewiesen wird und keine Auth- oder Guthabenzeile entsteht. Mit bestehenden Konten Anmeldung und Passwort-Wiederherstellung prüfen. Die Anmeldung und der Auth-Endpunkt müssen getrennt von Vercel geprüft werden, da der öffentliche Supabase-Schlüssel für Browser sichtbar ist. Der Registrierungsknopf kann weiterhin vorhanden sein, die Sperre greift im Auth-Dienst. Für die Testspieler nur notwendige Callback-URLs der geschützten Preview in Supabase freischalten.
4. **Geschützte Vercel-Preview erst danach erstellen.** Einen Tarif und eine Deployment-Protection-Einstellung wählen, die die gewählte Preview tatsächlich schützt. Zugang nur für die vorgesehenen Testpersonen einrichten. Vite-Build, Installationsbefehl und `dist` aus `vercel.json` verwenden. Für die Preview ausschließlich die URL und den Publishable-Key des Testprojekts als öffentliche Browser-Konfiguration hinterlegen. Datenbank-Admin-Zugang und Service-Role-Key bleiben serverseitig. Erst nach Freigabe aus dem dokumentierten Commit eine Preview erzeugen. Keine öffentliche Produktionsdomain zuordnen. In einem frischen privaten Browserfenster den Zugriffsschutz auch direkt auf eine statische Datei und eine Unterseite prüfen. Kommerzielle Anzeigen, Werbebelohnungen und Token-Käufe bleiben deaktiviert.
5. **Geschlossen abnehmen.** Worker kontrolliert wieder aktivieren und erfolgreiche Läufe beobachten. Mit vier bestehenden Testkonten einen Tisch vollständig durchspielen. Kartengeber, Sortieren, vier Runden, Gebühren, Weiter spielen, Lobby und erneuten Beitritt kontrollieren. Erwartete fachliche Buchungen mit der Datenbank abgleichen. Zusätzlich direkte Sichtbarkeit eigener und Sperre fremder Guthaben sowie privater Karten prüfen. Die geschützte Preview erst nach diesen Prüfungen freigeben.

## Rückfall

Bei einer fehlgeschlagenen Prüfung Zugang geschlossen halten. Das SQL-Skript bricht bei Abweichungen vor dem Commit vollständig ab. Nach einem erfolgreichen Commit den Altzustand nicht automatisch zurückschreiben. Seitdem entstandene Sitze, Spiele und Buchungen könnten dadurch verloren gehen. Frontend bei Bedarf auf die letzte geeignete geschützte Preview umstellen und die serverseitige Registrierungssperre beibehalten. Die Sicherung zuerst separat wiederherstellen und mit dem aktuellen Stand vergleichen. Datenrückspielung nur mit eigener Freigabe und dokumentiertem Umgang mit zwischenzeitlichen Buchungen. Das Archiv ist ein Nachweis für die historische Freigabe.
