# Testbericht · Glücksrad-Ton und Administrator-Anzeigename

4. Dezember 2026 · `codex/charwali-tischfreigabe` · Ausgehend von `b286e9f`

## Ergebnis

| Prüfung | Ergebnis |
| --- | --- |
| Glücksrad mit Ton | 20 abwechselnd hohe und tiefe Klicks über die 2,4 Sekunden lange Drehung. Die Abstände nehmen bei jedem Klick zu. Der letzte Klick beginnt nach 2,34 Sekunden. Die drei vorhandenen Gewinntöne folgen am Ende. |
| Glücksrad ohne Ton | Bei vorher deaktivierter Tonoption wird kein Audiokontext geöffnet. Drehung und Gewinnmeldung funktionieren. |
| Reduzierte Bewegung | Die sofortige Ergebnisanzeige spielt bei eingeschaltetem Ton nur die vorhandene Gewinnmelodie. |
| Drehfehler, Wiederholung und Abmeldung | Bei fehlgeschlagener oder bereits gebuchter Drehung bleibt die Ausgabe stumm. Nach einem Fehler verwendet der erneute Versuch dieselbe Anfrage-ID. Bei Abmeldung während der Drehung wird der Audiokontext geschlossen. |
| Administrator-Anzeigename | „Dostdar“ lässt sich im geschützten Bereich speichern und erscheint nach Neuladen wieder. Die Lobby zeigt weiterhin „Nasir60“. Ein zweites berechtigtes Konto erhält ein eigenes Feld. Ein unberechtigter Spieler namens Dostdar mit selbst gesetzten Administrator-Metadaten sieht den Bereich nicht. Nach simuliertem Rechteentzug wird der gespeicherte Name im Bereich nicht angezeigt. |
| Serverseitige Berechtigung und Spielstand | PostgreSQL akzeptiert ausschließlich die freigegebene Konto-ID für die Administration. Simulierte Administrator-Metadaten reichen nicht aus. Gewinnchancen, 24-Stunden-Sperre, einmalige Gutschrift, zusätzliche Guthabenfelder und die vorhandene Gebührenregression bestanden. |
| Build und Linter | Produktionsbuild erfolgreich. Linter mit Status 0 und 68 vorhandenen Warnungen. |

Der Anzeigename wird unter **Administration → Administrator-Anzeigename**
gespeichert. Die Einstellung gilt für das angemeldete Konto im jeweiligen
Browser. Die Anwendung schreibt dafür weder ins Spielerprofil noch in die
Datenbank. Die serverseitige Freigabe prüft weiterhin die interne Konto-ID.

## Testumgebung und Wiederholung

Chromium 156 testete den Produktionsbuild bei 390 Pixeln Breite mit
synthetischen API-Antworten. Der Test prüft Zeitpunkte und Frequenzen der
Oszillatoren im laufenden Web-Audio-Kontext. Eine Hörprobe über physische
Lautsprecher war nicht Teil der Prüfung.

Die SQL-Prüfung lädt das Testbasisschema und alle Migrationen in einen
temporären PostgreSQL-16-Container ohne Netzwerk. Sie verwendet synthetische
Konto-IDs und simuliert die Identität über die lokale `auth.uid()`-Funktion.
Die Online-Datenbank wurde für keine Prüfung verwendet.

1. `npm ci` ausführen und für den Browsertest zusätzlich `playwright-core`
   sowie Chromium bereitstellen.
2. Mit `VITE_SUPABASE_URL=http://127.0.0.1:54321 VITE_SUPABASE_PUBLISHABLE_KEY=charwali-test npm run build`
   bauen und mit `npm run preview -- --host 127.0.0.1 --port 4173 --strictPort`
   lokal starten. Der Browsertest fängt die API-Anfragen an Port 54321 ab.
3. `node tests/lobby/drehton-administratorname.mjs`,
   `bash tests/lobby/datenbank-regression.sh` und `npm run lint` ausführen.
