# CHARWALI · API-Rechte vor der Veröffentlichung

**Zweig** `codex/charwali-tischfreigabe` · **neue Migration** `202612070001_charwali_api_rechte.sql`

## Befund und Korrektur

Die bisherigen Migrationen sicherten einzelne App-Objekte, ließen aber auf einem älteren Supabase-Schema zusätzliche Tabellen- und Spaltenrechte stehen. RLS ersetzt die Tabellenrechte nicht. Insbesondere macht RLS ein erteiltes TRUNCATE-Recht nicht sicher.

Die neue Migration verfolgt eine Positivliste für `anon`, `authenticated` und indirekte `PUBLIC`-Rechte.

| Objekt oder Zugriff | Ergebnis |
| --- | --- |
| `spielstaende` | `authenticated` darf die vom Client benötigten Spalten der eigenen Guthabenzeile lesen. Direkte Schreibzugriffe sind auch auf das eigene Guthaben gesperrt. Die bestehenden serverseitigen Buchungswege bleiben nutzbar. |
| `charwali_spieler_karten` und `charwali_private_karten` | Die aktuelle Kartentabelle liefert dem Spieler nur die eigene Hand und den eigenen Sortierentwurf. Die nicht mehr vom Client genutzte Alt-Kartentabelle ist für beide API-Rollen geschlossen. Direkte Kartenschreibzugriffe und interne Austeilfunktionen sind gesperrt. |
| `charwali_profile` | Der Client liest nur das eigene Profil. Änderungen erfolgen über die bereits vorhandenen RPCs für Name, Land und Foto. Diese binden den Zielschlüssel an `auth.uid()`. Bestimmte Anzeigeinformationen anderer Spieler bleiben über den vorhandenen Tisch-RPC verfügbar. |
| Übrige bekannte App-Objekte | Für Tabellen, Views und Sequenzen in `public` mit dem Präfix `charwali_` sowie für `spielstaende` werden Alt-ACLs einschließlich Spaltenrechten bereinigt. Der gemeinsame in der Lobby benötigte Tisch- und Spielzustand bleibt lesbar. Direkte Sitzupdates bleiben ausschließlich für `bereit` und `zuletzt_aktiv` auf dem eigenen Sitz erlaubt. Der vorhandene Wartungstrigger benötigt auf der Tischtabelle nur `id` und `wartung`. |
| RPCs und SECURITY DEFINER | Die Aufrufrechte der CHARWALI-Funktionen werden zunächst entzogen und nur für die benötigten Signaturen neu erteilt. Interne Funktionen bleiben gesperrt. Vorhandene explizite Suchpfade bleiben erhalten. Für CHARWALI-Definer-Funktionen ohne Suchpfad wird `pg_catalog, public, pg_temp` gesetzt. API-Rollen verlieren das CREATE-Recht im öffentlichen Schema. |
| Standardrechte | Globale und für `public` erteilte Standard-ACLs der **ausführenden Migrationsrolle** werden für die beiden API-Rollen und `PUBLIC` bereinigt. Das betrifft Tabellen, Sequenzen und Funktionsausführung. Rechte für neue Client-Objekte müssen bewusst erteilt werden. |

Restriktive Policies begrenzen bei eigenen Guthabenzeilen, Profilen, Händen und Sitzupdates auch ältere, großzügigere Policies. Die Migration prüft wirksame Rechte und bricht als Transaktion ab, wenn unzulässige Tabellen-, Spalten-, Sequenz- oder Funktionsrechte über eine abweichende Rollenstruktur erhalten bleiben.

## Lokale Prüfungen

- Das isolierte Upgrade verwendet alle 29 Vorgängermigrationen, eine nachgebildete Alt-Kartentabelle, eine alte View und Definer-Funktion, zu breite Tabellen- und Spalten-ACLs, permissive RLS-Regeln sowie offene Standardrechte. Die Rechteprüfung verwendet PostgreSQL-Rollenwechsel und synthetische Konto-IDs.
- Verboten waren direkte Guthabenänderung am eigenen und am fremden Konto, direktes Anlegen und Löschen von Guthabenzeilen, TRUNCATE, Kartenzugriff auf Altobjekte und Kartenmanipulation, direkte Profiländerung, Änderung der Sitzzuordnung sowie Zugriff auf interne Buchungsfunktionen und Sequenzen. Fremde Guthaben und Karten lieferten keine Zeilen.
- Funktioniert haben das Lesen eigener Daten, Profiländerung und Foto über RPC, eigener Bereitschaftswechsel und Heartbeat, Lobby-RPC, tatsächlicher Spielstart und Kartenverteilung. Die Spiel- und Profilaktionen dieses Tests wurden zurückgerollt.
- Der Zeilenvergleich vor und nach der Migration und nach den Tests umfasste Auth-Konten, Profile, die **sechs synthetischen Guthaben mit 470 Token**, Gebühren, Spiele, Sitze und beide Kartentabellen. Er ergab keine Abweichung. Das ist ein separater Testbestand mit denselben Eckwerten, kein Zugriff auf den Nutzerbestand.
- Für später neu erstellte Tabellen, Sequenzen und Funktionen bestätigte der Test die entfallenen Standardrechte. Die lesende Katalogprüfung wurde ebenfalls ausgeführt.

```sh
bash tests/api-rechte/datenbank.sh
bash tests/lobby/datenbank-regression.sh
```

## Zielumgebung prüfen

`supabase/pruefung/charwali_api_rechte.sql` inventarisiert das gesamte öffentliche Schema lesend, einschließlich wirksamer Tabellen-, Spalten-, View- und Sequenzrechte, RLS-Regeln, Rollenmitgliedschaften, Funktionsinhabern, Definer-Suchpfaden und Standard-ACLs.

1. Prüfung vor und nach der Migration auf der vorhandenen lokalen Online-Kopie ausführen und die Guthaben zeilenweise vergleichen. Die echte Altdefinition von `charwali_private_karten` und unbekannte Views, Trigger oder Definer-Routinen dabei anhand der Katalogausgabe und ihrer Definitionen kontrollieren.
2. Andere Objektersteller und zusätzlich exponierte Schemas separat prüfen. Standardrechte anderer Rollen sowie nicht eindeutig der App zugeordnete Objekte außerhalb des Namensbereichs werden nicht pauschal verändert. Fremde Views oder Definer-Funktionen mit Zugriff auf App-Daten auf legitime Zugriffswege prüfen.
3. An der lokalen Kopie Anmeldung, Profilpflege, eigenen sichtbaren Spielstand, Karten, Bereitschaft und die Hintergrundjobs prüfen. Die historischen Auth-Trigger und zusätzliche RLS-Policies des Online-Schemas sind im Testbasisschema nicht vollständig enthalten.

Die Tests liefen lokal in temporären PostgreSQL-Containern. Bestehende Konten und Guthaben wurden nicht geändert. Es gab keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank.
