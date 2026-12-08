# Bestandsanmeldung und lokale Diagnose

Die Anmeldung in `ae5bc92` fragte für den Namensabgleich auch Land und Profilfoto ab. Eine fehlende optionale Spalte, ein API-Fehler und ein fehlendes lesbares Profil führten zur gleichen Meldung. Die Anmeldung liest jetzt den Spielernamen unter der von Supabase Auth bestätigten Benutzer-ID. Schlägt die Abfrage der optionalen Spalten wegen einer fehlenden Spalte fehl, kann die Lobby den Namen weiterhin laden. Das Guthaben wird unabhängig unter derselben Benutzer-ID gelesen.

Die versionierten RLS-Regeln in `202612070001_charwali_api_rechte.sql` gewähren `authenticated` die erforderlichen Spalten und begrenzen beide Abfragen auf `id = auth.uid()`. Ein älteres Konto mit korrekter Zuordnung benötigt deshalb keinen neuen Datensatz. Die Anmeldung schreibt weder Profil noch Guthaben und leitet die Benutzer-ID weder aus dem eingegebenen Namen noch aus veränderbaren Auth-Metadaten ab.

## Diagnose in CHARWALI

Der lokale Vite-Entwicklungsserver zeigt bei einem Fehler HTTP-Status, einen bekannten SQLSTATE- oder PostgREST-Code und eine sichere Meldung direkt an. Supabase-Antworten können vertrauliche Werte enthalten. Deshalb zeigt die App nur bekannte Fehlermeldungen sinngemäß an. Im Produktionsbuild erscheint die zusätzliche Diagnose nicht.

Die [SQL-Prüfung](../supabase/pruefung/charwali_bestandsanmeldung.sql) kann im Supabase SQL Editor lesend prüfen, ob Auth-Konto, Profil und Guthaben dieselbe ID haben und unter der Rolle `authenticated` sichtbar sind. Die E-Mail muss ausschließlich im SQL Editor eingesetzt werden. Die Prüfung gibt weder die E-Mail noch die Benutzer-ID, das Guthaben oder Zugangsdaten aus. Sie prüft PostgreSQL-Rechte und RLS. Der Status der gehosteten Data API wird dadurch nicht geprüft.

## Ergebnisse und offene Punkte

- Chromium mit simulierten API-Antworten und einem bereits vorhandenen Testprofil. Anmeldung und gespeichertes Guthaben funktionierten bei fehlender optionaler Profilspalte. Fehlende Profilzeile und HTTP 403 / SQLSTATE 42501 wurden unterschieden. Beim Fehler entstand keine Anwendungssitzung. Der simulierte vertrauliche Wert erschien nicht in der Oberfläche.
- Produktionsbuild und Lint erfolgreich, mit bestehenden Warnungen.
- Der erneute PostgreSQL-Test mit einem vor den Migrationen angelegten Konto und die Ausführung der SQL-Prüfung konnten nicht abgeschlossen werden. Docker brach beim Containerstart wegen fehlenden Speicherplatzes ab.
- Die konkrete Ursache bei Nasir60 im Projekt Charwali-Neu ist offen. Der unauthentifizierte HTTPS-Aufruf bestätigte lediglich, dass der Endpunkt einen API-Schlüssel verlangt. Er erlaubt keine Aussage zu Profilzuordnung, RLS oder dem Status der Data API. Für die weitere Diagnose genügt zunächst die angezeigte Zeile aus dem lokalen Entwicklungsserver.

Keine Online-Datenbankänderung, keine Migration, kein Merge und kein Deployment.
