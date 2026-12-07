# CHARWALI · Anzeigenverwaltung und API-Rechte

Stand 7. Dezember 2026. Geprüft wurde der Branch `codex/charwali-tischfreigabe` mit der zusätzlichen Migration `202612070002_charwali_anzeigen_entwuerfe.sql`. Die 30 bisherigen Migrationen wurden nicht bearbeitet.

## Ergebnis

Die Administration kann vorhandene Anzeigen über `charwali_anzeigen_admin()` lesen und über `charwali_anzeigen_entwurf_speichern(…)` als deaktivierte Entwürfe anlegen oder bearbeiten. Beide Funktionen prüfen bei jedem Aufruf die serverseitige Administratorzuordnung über `auth.uid()` und `charwali_administratoren`. Die Funktionen verwenden statisches SQL, qualifizierte Anwendungsobjekte und einen festen Suchpfad. `authenticated` erhält die zwei RPC-EXECUTE-Rechte zusätzlich zu den bisherigen 27. `anon`, `PUBLIC` und `service_role` erhalten dafür keine direkten EXECUTE-Rechte. Die Administratorzuordnung selbst bleibt für Spielerkonten unbeschreibbar.

Die direkten Tabellen- und Ansichtsrechte von `anon` und `authenticated` bleiben entzogen. Auch angemeldete CHARWALI-Administratoren benutzen die RPCs. Die Lobby-Ansicht liefert stets eine leere Ergebnismenge. Historische Zeilen mit aktivem Kennzeichen bleiben gespeichert und sind über die Administrations-RPC lesbar. Neue oder bearbeitete Anzeigen sind durch eine Datenbankbeschränkung nur mit `aktiv=false` zulässig. Die Oberfläche bietet keine Aktivierung und lädt keine externen Anzeigenmedien. Werbebelohnungen und Token-Käufe bleiben deaktiviert. Das kostenlose Informationsvideo und kostenlose Glücksrad bleiben verfügbar.

Die Migration führt keine Datenänderungen an Konten, Profilen, Guthaben, Gebührenbuchungen, Anzeigenbeständen oder Spielständen durch.

## Abgleich des aktiven Frontends

Der Einstieg über `src/main.jsx` lädt `src/App_neu.jsx`. Geprüft wurden die davon erreichbaren Datenbankzugriffe einschließlich der gemeinsamen Lobby- und Tischkomponenten. Sicherungskopien der Anwendung sind keine Einstiegspunkte des Builds.

| Bereich | Datenbankzugriff und Ergebnis |
| --- | --- |
| Guthaben | `spielstaende` liest `spielstand` nach `id`. Spaltenrecht und RLS erlauben nur die eigene Zeile. Selbst auf der eigenen Zeile fehlt das direkte Schreibrecht. |
| Profil | `charwali_profile` liest den eigenen Namen, Ländercode und das eigene Foto. Schreiben erfolgt über die Profil- und Foto-RPCs. |
| Verdeckte Karten | `charwali_spieler_karten` liefert die Karten und Sortierentwürfe des angemeldeten Spielers. Der Privatkarten-Alttabellenzugriff bleibt gesperrt. |
| Tischstatus | `charwali_spiele` und `charwali_sitzplaetze` bleiben für angemeldete Spieler lesbar. Die Realtime-Abonnements verwenden dieselben Tabellen. Direkt aktualisierbar sind ausschließlich `bereit` und `zuletzt_aktiv` auf dem eigenen Sitz. |
| Spiel und Lobby | Tischliste, Belegung, Länder, Vorschau, Beitritt, Einladungen, Ersatz, Spielaktionen und Training nutzen die freigegebenen RPCs. |
| Kommunikation | Die Tischchat-, Smiley- und Meldefunktionen nutzen die vorhandenen RPCs. Feedback kann eingereicht werden, die Verwaltungsaufrufe behalten ihre serverseitige Administratorprüfung. |
| Administration | Administratorkennung und Gebührenübersicht verwenden die vorhandenen RPCs. Normale Spieler erhalten beim Aufruf der Gebührenübersicht einen Berechtigungsfehler. Anzeigenzugriffe wechseln auf die zwei neuen RPCs. |
| Kostenlose Belohnungen | Status und Drehung des Glücksrads sowie Fortschritt, Status und Prämie des Informationsvideos verwenden die vorhandenen RPCs. |
| Anmeldung | Registrierung, Anmeldung, Abmeldung und Passwort-Wiederherstellung verwenden Supabase Auth. Die neuen RPCs berühren diesen Dienst nicht. |

## Standardrechte von `supabase_admin`

PostgreSQL-Standardrechte wirken bei der Anlage eines Objekts durch die jeweilige erstellende Rolle. Sie wirken weder rückwirkend auf vorhandene Objekte noch für jede andere Rolle. Die sichtbaren Anwendungsrechte wurden im isolierten Test auch bei breiten simulierten `supabase_admin`-Standardrechten eng gehalten. Das setzt voraus, dass die API-Rollen der privilegierten Verwaltungsrolle weder direkt noch indirekt angehören. Schreibrechte am Schema `public` für die API-Rollen müssen ebenfalls gesperrt bleiben.

Die tatsächlichen Standardrechte, Mitgliedschaften und Objekteigentümer der verwalteten Supabase-Instanz waren in diesem Lauf nicht verfügbar. Die Migration ändert die Verwaltungsrolle und ihre projektspezifischen Standardrechte nicht. Vor einer späteren Freigabe auf der lokalen Kopie mit `supabase/pruefung/charwali_api_rechte.sql` insbesondere globale und `public`-Standardrechte, Mitgliedschaften von `anon`, `authenticated`, `authenticator` und `service_role` sowie effektive Rechte und Eigentümer neuer Objekte prüfen. Breite Standardrechte für künftige Objekte bedeuten, dass jede Migration Grants ausdrücklich festlegen und anschließend mit den API-Rollen prüfen muss.

## Durchgeführte Regressionen

| Prüfung | Ergebnis |
| --- | --- |
| `bash tests/api-rechte/datenbank.sh` | Bestanden in isoliertem PostgreSQL 16. Alle 31 Migrationen, historische breite ACLs und RLS-Regeln, wirksame Spaltenrechte, private Karten, gemeinsame Spiel- und Sitzdaten, Spielstart und Kartenverteilung, 29 erlaubte RPC-Signaturen, serverseitige Administratorprüfung, Entwürfe, ungültige Werte, Veröffentlichungssperre und Werbebelohnungssperre geprüft. |
| Vorher-Nachher-Vergleich | Sechs künstliche Guthabenkonten mit 470 Token, 0 Abweichungen und 0 neue Konten. Strukturgleicher SQL-Vergleich der Zeilen in Konten, Profilen, Guthaben, Gebührenbuchungen, Karten, Spielen und Sitzen. Der Vergleich auf der echten Online-Kopie im Auftrag bezieht sich auf Migration 30. Für Migration 31 lag diese Kopie hier nicht vor. |
| `bash tests/lobby/datenbank-regression.sh` | Bestanden. Offline-Fristen, Altspiel, gebuchter Topf, Wiederöffnung des Chats, Gebühren, Konto-ID, Glücksrad mit 12-Stunden-Frist sowie parallele und einmalige Gutschriften für Video und Glücksrad. |
| Produktions-Build und Lint | Vite-Build mit lokalen Testvariablen erfolgreich. Lint erfolgreich mit Warnungen in vorhandenen Dateien. |
| Browser | Bestanden. Chromium gegen lokalen Produktions-Build mit simulierten Supabase-Antworten. Entwurf anlegen und bearbeiten, ausgeblendete Verwaltung für Spieler, Anzeigen- und Kaufsperre, fünf Einsatzgruppen, Chat, Feedback, Gebührenübersicht, PC-, Tablet- und Smartphone-Formate sowie Offline-PWA. Die UI-Tests ersetzen weder Realtime mit echten Sitzungen noch einen durchgehenden Supabase-Mehrspielertest. |
| Echter PostgREST und `pg_cron` | Zusätzliche Container konnten wegen fehlenden Speicherplatzes nicht starten. Diese Integrationsprüfungen stehen aus. |

## Abnahme auf der lokalen Kopie

1. Vor dem Einspielen von Migration 31 vollständige Vergleichsdaten für Konten, Profile, Guthaben, Gebühren, Spiele und Sitze erfassen. Anschließend den Zeilenvergleich wiederholen. Auf der in der Anfrage genannten Kopie müssen für die ursprünglichen Guthaben weiter sechs Konten, 470 Token und null Abweichungen vorliegen.
2. Effektive Rechte und verwaltete Rollen mit der lesenden Katalogabfrage prüfen. Ein normales Spielerkonto und ein separates Administratorkonto testen. Im Browser Entwurf speichern und laden. Weder alte aktive Zeilen noch neue Entwürfe dürfen in der Lobby erscheinen.
3. Mit mehreren Spielersitzungen gemeinsame Statusänderungen über Realtime beobachten und bestätigen, dass Karten und Guthaben fremder Spieler gesperrt bleiben. Bei geschlossenen Browsern die vorhandenen Worker und ihre Ausführungsprotokolle prüfen.

Dieser Lauf änderte ausschließlich den Quellbranch und isolierte Testdatenbanken. Die echte Online-Datenbank wurde nicht kontaktiert. Es erfolgte kein Merge und kein Deployment.
