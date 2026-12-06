# CHARWALI · Automatische Verteilung ohne Spieleranmeldung

**Zweig** `codex/charwali-tischfreigabe` · **Ausgangscommit** `72a7444`

## Ursache und Korrektur

Der sekündliche Job ruft `charwali_fristen_abarbeiten()` auf. Dieser sperrt den Tisch und ruft für die abgelaufene Geberfrist `charwali_gebuchte_hand_fortsetzen(tisch_id, NULL, true)` auf. Die Funktion prüft unter Sperre den gebuchten Spielstand, die Geberphase, die ursprünglichen Sitze und den Kartenbestand. Sie mischt das Serverdeck und berechnet vier private Hände.

Bis Migration `202612060005` speicherten der Worker und der manuelle Spiel-RPC die Hände beide über `charwali_karten_austeilen(uuid,jsonb)`. Deren Altdefinition stammt aus der installierten Datenbank. Das Testbasisschema hatte hierfür nur einen INSERT ohne Anmeldeprüfung. Im Test mit einer nachgebildeten Altdefinition führt die fehlende Spieler-ID im Cron-Kontext zur gemeldeten Ausnahme `P0001: Nicht angemeldet.`. Der Worker fängt Fehler pro Tisch ab. Ein erfolgreicher Status in `cron.job_run_details` kann deshalb zugleich mit einer fehlgeschlagenen Tischaktion auftreten.

Migration `202612060006_charwali_automatische_verteilung.sql` trennt das Speichern der Karten an dieser Stelle:

- Beim manuellen Verteilen führt der authentifizierte Geber weiterhin über den normalen Spiel-RPC dieselbe installierte Kartenfunktion aus. Die Prüfungen für Sitz, Geber, Phase und Revision bleiben wirksam.
- Der Worker schreibt seine eigenen Karten in `charwali_spieler_karten`, aus der auch Sortierung, Aufdecken und die private Kartenansicht lesen. Er verwendet die bereits vorhandenen PostgreSQL-Rechte und erzeugt keine Spieleridentität. Der Übergang in die Sortierphase setzt voraus, dass alle vier Hände in derselben Transaktion gespeichert wurden.
- Job und Fortsetzungsfunktion bleiben für `anon`, `authenticated` und `service_role` direkt gesperrt. Die Migration ändert keine Karten-RLS und keine öffentlichen Spiel-RPCs. Beide Verteilwege behalten die gemeinsame Tisch- und Spielzeilensperre. Sie nutzen die vorhandene Hand-ID und den gebuchten Topf. Die neue Verteilung ruft keine Einsatz- oder Gebührenbuchung auf.

Die Migration `202612060005_charwali_offline_fristen.sql` bleibt unverändert. Die Windows-Datenbank wurde nicht eingesehen. Die Tests modellieren die gemeldete Anmeldeprüfung des installierten Altbestands, mit allen versionierten Migrationen und der tatsächlich genutzten privaten Kartentabelle. Die installierte Altdefinition lässt sich in der Windows-Testdatenbank mit dieser Leseabfrage abgleichen.

```sql
select pg_get_functiondef('public.charwali_karten_austeilen(uuid,jsonb)'::regprocedure);
```

## Ergebnisse

| Prüfung | Beobachtung |
| --- | --- |
| Reproduktion vor der Korrektur | Der Worker meldete innerhalb einer Transaktion mit anschließendem Rollback `P0001: Nicht angemeldet.`. Die Hand blieb in `neuerGeber` mit Revision 238, Topf 20, vier besetzten Sitzen und ohne Karten. |
| Manuelle Verteilung | Ein anderer Sitzinhaber und ein nicht am Tisch sitzendes Konto wurden abgewiesen. Der Geber mit veralteter Revision wurde abgewiesen. Mit der aktuellen Revision leitete der RPC die Speicherung an dieselbe Altdefinition weiter. Die Prüfschreibvorgänge enthielten die UID des Gebers. Der Test wurde zurückgerollt. |
| Automatische Verteilung | Der echte sekündliche `pg_cron`-Job verteilte im vorhandenen Spiel vier Hände zu je 13 Karten. Der Schreibkontext hatte bei allen vier Zeilen `auth.uid() IS NULL`. Die Hand wechselte mit unveränderter Hand-ID, Topf 20 und Revision 239 in `verteilen`. |
| Rechte und Datenschutz | Normale Spieler konnten weder Worker noch Fortsetzungsfunktion aufrufen, noch direkt Karten schreiben. Ein Sitzinhaber konnte genau seine eigene Hand lesen, ein Außenstehender keine Karten. Die Definition der alten Kartenfunktion blieb identisch. |
| Wiederholte Job-Ausführung | Es blieben insgesamt genau 52 verschiedene Karten. Der Zeilenvergleich bestätigte identische Konten, Guthaben, Sitze und Gebührenbuchungen. |

## Wiederholung

```sh
bash tests/automatische-verteilung/cron-ohne-anmeldung.sh
bash tests/lobby/datenbank-regression.sh
```

Der erste Test startet einen separaten PostgreSQL-16-Container mit `pg_cron`, ohne Portfreigabe. Er installiert zuerst alle Migrationen bis `202612060005` sowie die nachgebildete Altdefinition und spielt danach die Korrekturmigration ein. Der zweite Test prüft die bestehende Lobby-, Kommunikations-, Gebühren- und Offline-Funktionalität lokal.

Die Windows-Testdatenbank und die Online-Datenbank wurden nicht verwendet. Es gab keinen Merge und kein Deployment.
