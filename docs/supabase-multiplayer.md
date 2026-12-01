# Supabase für den Multiplayer-Client

Die Migration `supabase/migrations/202612010001_charwali_multiplayer.sql`
basiert auf dem Schemaexport des Supabase-Projekts. Sie verwendet die
vorhandenen Tabellen, Pack-Spalten und Buchungsfunktionen. Beim Anwenden
werden keine Konten, Guthaben oder Spielzeilen umgeschrieben. Die
Migration und der neue Client müssen zusammen bereitgestellt werden,
da die Migration ältere direkte Spiel- und Kartenupdates sperrt.

Legacy-Spiele ohne Revisionsnummer werden nur im unbebuchten Wartezustand
übernommen. Alte Spiele mit unklarer Abrechnung brauchen eine Prüfung pro
Tisch. Aktive neue Hände behalten ihre Sitzplätze auch bei einer
Verbindungsunterbrechung. Betroffene Spieler können mit demselben Konto
wieder beitreten. Eine automatische Erstattung für aufgegebene Hände ist
nicht Teil der bestehenden Abrechnung.

## Vertrag des neuen RPC

`charwali_spiel_aktion(p_tisch_id, p_revision, p_aktion, p_argumente)`
liefert ein JSON-Objekt mit `erfolg` und optional `meldung`. Der Typ
von `p_tisch_id` entspricht dem bestehenden Tabellenschema. Der Server
ermittelt den Akteur aus `auth.uid()`, prüft Tischmitgliedschaft und
Phase und sperrt die Tisch-/Spielzeile innerhalb derselben Transaktion.
Jede akzeptierte Aktion erhöht `spielstatus.revision`. Bei einem
Revisionskonflikt erfolgt keine Zustands- oder Guthabenänderung.
Für unabhängige Pack-Freigaben ist die Hand-ID zusammen mit Phase und
Spieler-ID entscheidend. Wiederholte Freigaben dürfen keine zweite
Freigabe auslösen.

| Aktion | Serverseitiger Übergang |
| --- | --- |
| `ziehen` | Prüft vier besetzte und bereite Sitze. Bucht den Einsatz einmal pro Hand. Zieht in der Reihenfolge der festen Sitzplätze und speichert bei eindeutigem Höchstwert die Benutzer-ID in `kartengeber_id`. Bei Gleichstand ziehen nur die Beteiligten erneut, ohne erneute Abbuchung. |
| `verteilen` | Prüft `kartengeber_id = auth.uid()` und die Geberphase. Mischt ein einziges Deck und speichert 13 Karten pro Spieler, beginnend rechts vom Geber. Schreibt `verteilen` und die vier privaten Hände gemeinsam. |
| `packs_speichern` | Akzeptiert `{ handId, packs }` mit vier Listen von Karten-IDs. Prüft Besitz, Eindeutigkeit, Packgröße, Vierling und absteigende Stärke. Speichert die Packs privat. Startet nach der vierten Freigabe Runde eins rechts vom Geber. |
| `aufdecken` | Prüft, wessen Aufdeckzug ansteht, und veröffentlicht nur dessen gespeichertes Pack für die aktuelle Runde. Nach der vierten Aufdeckung wertet der Server die Runde aus und bucht die Auszahlung in derselben Transaktion genau einmal. Bei Gleichstand gewinnt der zuletzt Aufdeckende. Der höchste Vierling erhält nach Runde eins den ganzen Topf und beendet die Hand. |
| `naechste_runde` | Beginnt nach dem vierten Aufdecken in Runde eins bis drei die nächste Runde rechts vom Gewinner. |
| `weiterspielen` | Startet an einem vollständigen Tisch eine neue Hand mit dem Gewinner der vierten Runde bzw. dem Vierling-Gewinner als Geber. Bucht den neuen Einsatz genau einmal oder belässt bei Ablehnung die alte Auswertung und alle Guthaben. |
| `verlassen` | Gibt beim Spielabschluss ausschließlich den eigenen Platz frei. Verändert weder Guthaben noch die Auswertung der übrigen Spieler. |

Gemeinsamer lesbarer Zustand für angemeldete Spieler in `charwali_spiele`:

- `phase` und `kartengeber_id` als Spalten. `spielstatus` enthält
  `revision`, eine pro Hand eindeutige `handId` sowie `topf`.
- `ziehungen` enthält Einträge `{ spielerId, karte }`.
  `gleichstandSpieler`, `fertigIds` und `aufdeckReihenfolge` enthalten
  Benutzer-IDs. Die Reihenfolge verwendet feste Sitzplätze, die Darstellung
  dreht die Sitze für jeden Browser.
- `runde` ist nullbasiert. `aufdeckPosition` reicht von 0 bis 4.
  `aktuelleAufdeckungen` enthält `{ spielerId, karten }` erst ab
  Aufdeckung. `rundeErgebnisse` enthält je Runde `gewinnerId`.
  Die Schlussphasen sind `auswertung` und `vierling`, im zweiten Fall
  mit `vierlingRang` und der Gewinner-ID in `kartengeber_id`.
- Hände und nicht aufgedeckte Packs bleiben serverseitig privat. Der
  Client liest sein eigenes Guthaben aus `spielstaende` und schreibt
  keine Guthaben. Serverseitige Auszahlungen müssen vorhandene
  Spielstandfelder erhalten und dürfen bei einem fehlenden Guthabensatz
  keinen Ersatzwert anlegen.

## Teilfreigabe

Die Folgemigration `202612010002_charwali_tischwartung.sql` markiert Tisch
1 und 2 über `charwali_tische.wartung`. Client, Tischbeitritt und Spiel-RPC
verwenden dieselbe Einstellung. Die automatische Sitzplatzbereinigung
überspringt Wartungstische. Die fünf Tische, alte Spielstände und
Guthaben bleiben erhalten. Tisch 3–5 bleiben verfügbar.

Bei einer späteren Freigabe von Tisch 1 oder 2 muss der jeweilige Altstand
zuerst gesondert abgeglichen werden. Die Wartungseinstellung ersetzt
diesen Abgleich nicht.
