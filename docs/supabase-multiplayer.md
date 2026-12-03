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
| `ziehen` | Erlaubt das Ziehen dem zuerst eingetretenen Spieler und prüft vier besetzte und bereite Sitze. Bucht den Einsatz einmal pro Hand. Zieht in der Reihenfolge der festen Sitzplätze und speichert bei eindeutigem Höchstwert die Benutzer-ID in `kartengeber_id`. Bei Gleichstand ziehen nur die Beteiligten erneut, ohne erneute Abbuchung. |
| `verteilen` | Prüft `kartengeber_id = auth.uid()` und die Geberphase. Mischt ein einziges Deck und speichert 13 Karten pro Spieler, beginnend rechts vom Geber. Schreibt `verteilen`, die vier privaten Hände und den gemeinsamen Startzeitpunkt. Die Sortierzeit beginnt nach 5,2 Sekunden Austeilanimation. |
| `packs_speichern` | Akzeptiert `{ handId, packs }` mit vier Listen von Karten-IDs. Prüft Besitz, Eindeutigkeit, Packgröße, Vierling und absteigende Stärke. Speichert die Packs privat. Startet nach der vierten Freigabe Runde eins rechts vom Geber. |
| `aufdecken` | Prüft, wessen Aufdeckzug ansteht, und veröffentlicht nur dessen gespeichertes Pack für die aktuelle Runde. Nach der vierten Aufdeckung wertet der Server die Runde aus und bucht die Auszahlung in derselben Transaktion genau einmal. Bei Gleichstand gewinnt der zuletzt Aufdeckende. Nach Runde eins bis drei beginnt die nächste Runde automatisch rechts vom Gewinner. Drei Sekunden lang bleibt die vorherige Aufdeckung sichtbar. Der höchste Vierling erhält nach Runde eins den ganzen Topf und beendet die Hand. |
| `weiterspielen` | Nimmt mit `{ handId }` zunächst drei persönliche Zustimmungen entgegen. Danach bestätigt der Gewinner der vierten Runde bzw. der Vierling-Gewinner als neuer Geber. Seine Bestätigung prüft alle vier Guthaben und bucht den Einsatz einmalig. Bei fehlendem Guthaben bleiben Zustimmungen, Auswertung und Guthaben erhalten. |
| `verlassen` | Gibt im unbebuchten Wartezustand oder beim Spielabschluss den eigenen Platz frei. Bei nachweislich leerem Topf werden die abgeschlossene Hand, ihre Karten und die Bereitschaft zurückgesetzt. Die übrigen Spieler behalten ihre Plätze. Guthaben werden dabei nicht verändert. |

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

## Zeitgesteuerte Runden und Tischreset

`202612020001_charwali_runden_und_tischreset.sql` folgt auf die ersten
beiden Migrationen. Der Client benötigt diese Migration für automatische
Rundenwechsel. Bereits ausgezahlte Zwischenrunden an verfügbaren Tischen
werden beim Anwenden weitergeschaltet. Leere Tische mit einer
abgeschlossenen Hand und einem Topf von null werden beim nächsten
Beitritt bereinigt, falls sie vor dem Update verlassen wurden.
Spielstände mit einem fehlenden oder positiven Topfwert bleiben zur
Prüfung erhalten.

Der Kartenton ist [Contact1.wav von BMacZero](https://freesound.org/people/BMacZero/sounds/96127/),
bezogen als MP3-Vorschau unter [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

## Eintrittsreihenfolge und Fortsetzung

`202612020002_charwali_tischentscheidungen.sql` muss zusammen mit dem
aktualisierten Client bereitgestellt werden. Die Migration ergänzt eine
serverseitige `eintrittsnummer` für jede Sitzbelegung. Bereits belegte Plätze
werden nach Platznummer eingeordnet, da ihre ursprüngliche Eintrittsreihenfolge
im verfügbaren Zustand fehlt. Ab dann erhält jede neue Belegung eine eigene
Eintrittsnummer. Die Zustimmungen zur Fortsetzung stehen als Spieler-IDs in
`spielstatus.weiterIds` und gehören zur abgeschlossenen Hand.

## Spielerwechsel und verwaiste Tische

`202612030001_charwali_geber_und_tischzustand.sql` muss vor dem neuen Client
angewendet werden. Die Lobby prüft den Tisch vor dem ersten Laden und danach
alle 30 Sekunden. Sitze ohne Lebenszeichen seit mehr als 90 Sekunden werden
nur im unbebuchten Wartezustand oder nach belegter Abrechnung freigegeben.
Laufende Hände und unklare Altstände behalten ihre Sitzplätze und Einsätze.

Sobald nach einer abgerechneten Hand ein Sitz frei wird, entfernt der Server
die alten Karten, Packs und Zustimmungen und setzt die Bereitschaft zurück.
Der Rundensieger behält das Geberrecht, solange er am Tisch bleibt. Wenn alle
vier bereit sind, kann er über „Karten verteilen“ direkt austeilen.
Die Aktion `verteilen` bucht den Einsatz und teilt die Karten in derselben
Transaktion aus. Der Server prüft vor jeder einzelnen Zustimmung das
Guthaben des Spielers und vor der Buchung die Guthaben aller vier Spieler.
Hat er den Tisch verlassen, zieht der zuerst eingetretene verbleibende Spieler
bei vier bereiten Spielern erneut für alle vier. Bei unveränderter Besetzung
gilt weiterhin die individuelle Zustimmung über `weiterspielen`.

## Spielgebühr und Abrechnung

`202612030002_charwali_spielgebuehr.sql` aktiviert 5 % für neu begonnene
Hände. Bereits laufende Hände werden zu ihren bisherigen Konditionen
abgerechnet. Die Gebühr wird vom Bruttogewinn einbehalten. Normale
Runden zahlen den Einsatz eines Spielers als Bruttogewinn aus. Bei einem
Vierling ist der ganze verbleibende Topf der Bruttogewinn.

Token bleiben ganzzahlig. Bei jeder Auszahlung bucht der Server die
Differenz zwischen der auf ganze Token abgerundeten Gebühr auf alle bisher
abgerechneten Bruttogewinne der Hand einschließlich dieser Auszahlung und
der entsprechenden Gebühr vor der Auszahlung. Bei vier Bruttogewinnen zu
5 Token wird damit insgesamt 1 Token Gebühr gebucht. Ein Vierling mit
20 Token brutto kostet ebenfalls 1 Token.

Jede neue Auszahlung schreibt einen Beleg nach
`charwali_gebuehrenbuchungen`. Der Schlüssel aus Hand-ID und Runde
verhindert eine doppelte Buchung. Dieselbe Datenbanktransaktion verringert
den offenen Topf um brutto, erhöht das Guthaben des Gewinners um netto und
bucht die Differenz als Gebühr. Der Bestand an einbehaltener Spielgebühr
ist die Summe der Spalte `gebuehr`. Beim Tischreset bleiben die Belege
erhalten. Der Client zeigt den Gebührensatz am Handanfang und danach
nur das aktuelle Rundenergebnis mit Nettogewinn.

### Migrationsreihenfolge

Auf einer Datenbank mit dem vorausgesetzten Charwali-Basisschema werden
nur die jeweils noch ausstehenden Migrationen in dieser Reihenfolge
angewendet. Danach folgt der Client.

1. `202612010001_charwali_multiplayer.sql`
2. `202612010002_charwali_tischwartung.sql`
3. `202612020001_charwali_runden_und_tischreset.sql`
4. `202612020002_charwali_tischentscheidungen.sql`
5. `202612030001_charwali_geber_und_tischzustand.sql`
6. `202612030002_charwali_spielgebuehr.sql`
7. `202612030003_charwali_fortsetzung_und_verteilung.sql`
