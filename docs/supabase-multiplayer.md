# Supabase für den Multiplayer-Client

Der Client auf Basis von `1c31599` verwendete direkte Updates auf
`charwali_spiele` sowie die vorhandenen Buchungs- und Austeil-RPCs. Im
Repository lagen keine Supabase-Migrationen. Der korrigierte Client benötigt
den unten beschriebenen RPC. Vor einer Bereitstellung müssen seine
Implementierung und die bestehenden Definitionen gemeinsam in einer
isolierten Supabase-Instanz geprüft werden.

## Benötigte vorhandene Definitionen

Ein Schema-only-Export oder die Originalmigrationen reichen. Inhalte der
Tabellen, Kontodaten und Schlüssel werden dafür nicht benötigt.

- `public.charwali_tische`, `public.charwali_sitzplaetze`,
  `public.charwali_spiele` und `public.charwali_spieler_karten`, jeweils mit
  Spaltentypen, Defaults, Constraints, Indizes, Triggern, Grants und
  RLS-Policies. Relevant sind insbesondere die eindeutige aktive Spielzeile
  je Tisch, private Lesezugriffe auf Karten sowie die Sperrung der
  Sitzplatzfreigabe während einer laufenden Hand.
- `public.spielstaende`, `public.charwali_profile` und alle darin
  referenzierten Guthaben- oder Buchungstabellen mit Triggern, Grants
  und RLS-Policies. Dazu gehören die Funktionen für das Initialisieren
  bestehender Guthaben, Einsatzbuchungen und Auszahlungen.
- Vollständige Funktionsdefinitionen einschließlich Signaturen, Rückgabetypen,
  Rollen und Grants für `charwali_tisch_beitreten`,
  `charwali_tisch_verlassen`, `charwali_spiel_einsatz_buchen` und
  `charwali_karten_austeilen` samt der von ihnen aufgerufenen Helfer.
- Die Supabase-Realtime-Publikation für `charwali_spiele` und
  `charwali_sitzplaetze` sowie die zugehörigen Leserechte.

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

Öffentlich lesbarer Zustand für Tischmitglieder in `charwali_spiele`:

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

Der alte Client schreibt Tischphasen direkt. Die Migration muss solche
Schreibzugriffe unterbinden und laufende alte Spiele vor der Umschaltung
prüfen. Ein pauschaler Reset von Konto-, Guthaben- oder Spieldaten ist
für diesen Übergang ungeeignet.
