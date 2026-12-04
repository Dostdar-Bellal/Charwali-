# Testbericht · CHARWALI-Administration und Glücksrad

Stand 4. Dezember 2026. Entwicklungszweig `codex/charwali-tischfreigabe`,
Ausgangscommit `c7a5b11`.

## Umfang

Die neue Migration ergänzt eine serverseitige Administratorliste, die
Gebührenübersicht, das Abschlussjournal und das Glücksrad. Die Änderungen
wurden ausschließlich mit synthetischen Konten, Guthaben und Tischen in
einer isolierten Umgebung geprüft. Die Online-Datenbank wurde nicht
angesprochen. Ein Deployment fand nicht statt.

## Datenbasis und Freigabe

- PostgreSQL 16.16, PostgREST 12.2.12, GoTrue 2.177.0, Chromium 156 und
  Vite-Produktionsbuild. Die Datenbank wurde mit
  `tests/gebuehren/basisschema.sql` und den versionierten Migrationen aufgebaut.
- Die Migration übernimmt vorhandene Gebührenbuchungen und protokolliert
  künftig abgeschlossene Hände dauerhaft. Bei der Übernahme stehen eine
  Gebührenbuchung in Runde 4 sowie ein in Runde 1 ausgezahlter Bruttotopf
  von vier Tischeinsätzen für einen Abschluss. Noch vorhandene
  abgeschlossene Spielstände mit Hand-ID werden ebenfalls erfasst.
  Historische gebührenfreie Hände ohne erhaltenen Spielstand und Hand-ID
  lassen sich nicht rekonstruieren.
- Die Berichtszeitzone ist Europa/Berlin. Die Woche beginnt am Montag.
  Die Einnahmen entsprechen den gebuchten Gebühren in Token.
- Die Administratorliste ist an vorhandene Auth-Konto-IDs gebunden und
  startet leer. Ein Datenbank-Administrator verwaltet die Einträge in
  `public.charwali_administratoren` über eine vertrauenswürdige
  Datenbankverbindung. Der folgende Befehl gilt für ein isoliertes Testkonto.

  ```sql
  insert into public.charwali_administratoren (spieler_id)
  values ('HIER-DIE-UUID-DES-TESTKONTOS-EINSETZEN'::uuid);
  ```

- Ein kostenloser Dreh setzt ein gültiges vorhandenes Token-Guthaben
  voraus, wie es auch für den Spielbetrieb erforderlich ist. Der
  Wartezeitraum misst 24 Stunden ab der letzten erfolgreichen Buchung.
  Das Gewinnjournal speichert Anfrage-ID, Herkunft, Zeitpunkt und Betrag.
- Für den späteren Werbedreh sind das Herkunftsfeld im Journal und der
  serverseitige Status `werbedrehAktiv: false` vorbereitet. Derzeit erlaubt
  das Journal ausschließlich kostenlose Drehungen. Ein späterer
  Werbedreh erfordert nach Anbieterwahl und rechtlicher Prüfung einen
  serverseitig verifizierten Anbieternachweis und eine eindeutige
  Anbieter-Ereignis-ID für die einmalige Buchung.

## Prüfungen

- **Migration.** In einer separaten Datenbank wurden Auth-Konten,
  vollständige Guthaben-JSONs und Gebührenbelege vor und nach der Migration
  verglichen. Eine regulär abgeschlossene Hand, ein Vierling und ein
  vorhandener gebührenfreier Abschluss wurden übernommen. Eine teilweise
  abgerechnete Hand wurde nicht als abgeschlossen gezählt.
- **Bestehende Gebührenlogik.** `tests/gebuehren/abrechnung.sql` bestand
  einschließlich Rundung, doppelter Buchung, Altspiel und zusätzlicher
  Felder im Guthaben-JSON.

- **Administration und API.** Das berechtigte Testkonto sah den Button
  und die Gebührenübersicht. Normale und anonyme Konten wurden beim
  direkten RPC-Aufruf abgewiesen. Ein selbst gesetztes Administratorfeld
  in den Benutzer-Metadaten verlieh keinen Zugriff. Direkte Lese- und
  Schreibzugriffe auf die geschützten Journale sowie ein API-Versuch zum
  Ändern fremden Guthabens wurden abgewiesen. Geprüft wurden außerdem der
  Entzug der Berechtigung, die Berliner Kalendergrenzen und die
  Seitennavigation der Gebührenbuchungen.
- **Glücksrad und Guthaben.** Zehn parallele Anfragen mit verschiedenen
  Anfrage-IDs erzeugten zusammen genau eine Gutschrift. Zwei parallele
  Aufrufe mit derselben Anfrage-ID lieferten denselben Gewinn; eine
  Wiederholung nach Ablauf erzeugte ebenfalls keine zweite Buchung. Eine
  gleichzeitige Spielauszahlung ging vollständig in denselben
  Guthabenstand ein. Ein absichtlich ausgelöster Zahlenüberlauf rollte
  den Gewinnbeleg zurück. Die Felder des vorhandenen Guthaben-JSONs und
  die Gebühren blieben erhalten. Ein simulierter Werbenachweis wurde
  abgewiesen.
- **Lobby im Browser.** Bei 390 Pixeln Breite wurden die sechs
  Gewinnchancen, der animierte Dreh, die Gewinnmeldung, das aktualisierte
  Guthaben und der Countdown nach Neuladen geprüft. Der Produktionsbuild
  war erfolgreich. Der Linter endete mit Status 0 und 68 vorhandenen
  Warnungen im Repository.
- **Fünf Spieltische.** In 20 unabhängigen Chromium-Spielersitzungen
  bestanden Anmeldung, Tischbeitritt, Bereitschaft, Geberziehung,
  Austeilen, Sortieren und Aufdecken. Die Anzeige der vierten Runde und
  die Endguthaben stimmten mit der Datenbank überein. Die Tischpaare 1/2
  und 3/4 liefen jeweils parallel. Die Clients synchronisierten per Polling.
  Das Abschlussjournal enthielt fünf Spiele und das Gebührenjournal
  20 Buchungen.

| Tisch | Abgerechnete Runden | Bruttotopf | Gebühr | Netto |
| --- | ---: | ---: | ---: | ---: |
| 1 | 4 | 20 | 1 | 19 |
| 2 | 4 | 40 | 2 | 38 |
| 3 | 4 | 80 | 4 | 76 |
| 4 | 4 | 200 | 10 | 190 |
| 5 | 4 | 400 | 20 | 380 |
| **Gesamt** | **20** | **740** | **37** | **703** |

- **Vier-Browser-Regression.** Spielerwechsel, Guthabensperre, Fortsetzung
  nach Einzelzustimmungen und eine weitere Hand mit Vierling bestanden.
  Der ältere Test erwartete bei Runde 4 noch das sofortige Ausblenden der
  Karten. Er prüft jetzt die vorhandene Anzeige der vier letzten Packs,
  den markierten Gewinner und das anschließende Ausblenden. Der erste
  reguläre Abschluss und der Vierling ergaben im Abschlussjournal zusammen
  zwei Spiele. Diese Prüfung verwendete ebenfalls Polling.

## Wiederholung

1. In einer leeren, separaten PostgreSQL-Datenbank die Auth-Testumgebung,
   das Basisschema, fünf Tische mit je vier Sitzen und die acht
   versionierten Migrationen einrichten. Für den Fünf-Tische-Test
   ausschließlich in dieser Testdatenbank Tisch 1 und 2 freischalten
   und `tests/gebuehren/standardkarten.sql` laden.
2. `npm ci`, `npm run build` und `npm run lint` ausführen. Für die
   Browserprüfungen zusätzlich `playwright-core` und Chromium bereitstellen.
3. `CHARWALI_TEST_API` und `CHARWALI_TEST_APP` auf die lokalen
   HTTP-Adressen mit `127.0.0.1` setzen. `CHARWALI_TEST_DB_CONTAINER`
   benennt den lokalen PostgreSQL-Container. Die Tests benötigen den
   lokalen Auth-Service-Schlüssel in `CHARWALI_TEST_SERVICE_KEY` und
   für die Lobby-Prüfung auch den öffentlichen Schlüssel in
   `VITE_SUPABASE_PUBLISHABLE_KEY`. Die App mit denselben lokalen
   Supabase-Einstellungen bauen.
4. `tests/gebuehren/abrechnung.sql` in der isolierten Testdatenbank
   ausführen. Danach `node tests/gebuehren/fuenf-tische-browser.mjs`,
   gefolgt von `node tests/lobby/administration-gluecksrad.mjs`.
   Die Lobby-Prüfung kann Gebühren aus dem vorherigen Durchlauf lesen.
   `node tests/gebuehren/vier-browser.mjs` benötigt einen separaten
   frischen Spielbestand ohne den Standardkarten-Trigger.
