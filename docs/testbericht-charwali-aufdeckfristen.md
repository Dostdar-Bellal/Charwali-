# CHARWALI · Aufdeckfristen, Verwarnungen und Ersatzplätze

## Regeln

Die fünf normalen Tische speichern für jeden Zug eine serverseitige Frist
von 15 Sekunden. Während der kurzen Rundenpause läuft sie noch nicht.
Alle sehen am Profil des Spielers am Zug bis zu 15 waagerechte Striche.
15–11 sind grün, 10–6 gelb und 5–1 rot. Ein Tick begleitet das Abnehmen der
Striche. Rechtzeitiges Aufdecken beendet die Anzeige sofort. Nach einem
Reload kann der Browser für die Töne eine erneute Benutzerinteraktion erfordern.

Nach Fristablauf deckt der Server das vorhandene Pack auf, zeigt eine
Verwarnung und startet den nächsten Zug. Das automatisch aufgedeckte Pack
ist von der aktuellen Gewinnwertung ausgeschlossen. Ein rechtzeitig
aufgedeckter Vierling gewinnt nach den bestehenden Regeln. Wird ein
alleinstehender Vierling versäumt, ordnet der Server dessen neun übrige
Karten für die späteren Packs. Der Trainingsmodus läuft separat weiter.

Die vierte Verwarnung eröffnet eine Rückmeldefrist von 60 Sekunden. Die
Spielehalle zeigt währenddessen die Zahl möglicher Ersatzplätze.
Bestätigt der Spieler rechtzeitig, bleibt sein Platz erhalten. Andernfalls
vermittelt das System nach Abrechnung der aktuellen Hand in der Reihenfolge
der Vormerkungen. Berechtigt sind Spieler mit Profil, ausreichendem
Guthaben für den nächsten Einsatz, ohne Sitz an einem normalen Tisch und
ohne aktiven Trainingsraum.
Ohne geeigneten Bewerber bleibt der Platz frei. Die verbliebenen Spieler
können dann wieder einladen. Ein neues Spiel beginnt mit neuen Zählern.

Versäumen vier Spieler ihre Frist in derselben Runde, beendet der Server die
Hand, verbucht den noch offenen Topf einmalig und gibt alle Sitze frei.
Die Administratorübersicht zeigt den Buchungsgrund „Alle Aufdeckfristen
versäumt“. Bereits ausgezahlte Gewinne bleiben bestehen. Die reguläre Gebühr
bleibt 5 %. Eine Kontosperre verhindert doppelte Sitzzuweisungen bei
parallelen Beitritten. Eine Vormerkung zieht keinen Einsatz ab.

An einem vollen oder spielenden Tisch sind Platzauswahl, Erstellung und
Kopierfunktionen für Einladungen deaktiviert. Wenn ein Sitz frei ist und
keine Hand läuft, werden sie automatisch wieder bedienbar. Die
Reservierungsdauer beträgt weiterhin fünf Minuten. Bei „Willkommen“
steht der gespeicherte Spielername in seiner Schriftrichtung.

## Migrationen und Hintergrundverarbeitung

1. **202612050007_charwali_aufdeckfristen.sql** ergänzt Aufdeckfrist,
   sichere Rundenauswertung und den gesonderten Gebührenbuchungsgrund.
2. **202612050008_charwali_ersatzspieler.sql** ergänzt Rückmeldung,
   Vormerkung, Sitzvergabe und Belegungsinformationen für die Lobby.
3. **202612050009_charwali_fristen_worker.sql** ersetzt den bisherigen
   Sortierauftrag durch **charwali-fristen**, der jede Sekunde Sortier-,
   Aufdeck- und Rückmeldefristen prüft.

Für den Betrieb ohne verbundene Browser muss pg_cron auf dem
Datenbankserver verfügbar und geladen sein. Die dritte Migration
installiert die Erweiterung, wenn sie auf dem Server verfügbar ist,
und registriert den Job. In PostgreSQL-Umgebungen ohne die Erweiterung
kann ein separater Prozess dieselbe Worker-Funktion ausführen.
Verbundene Sitzspieler lösen außerdem bei Bedarf eine Prüfung aus.
Fristen und Aufdeckzüge werden auf derselben Tischzeile serialisiert.
Der Gebührenbeleg ist pro Hand und Runde eindeutig.

## Lokale Prüfungen

PostgreSQL 16, Chromium 156 und WebKit 27.2 im iPhone-Bildschirmprofil.
Alle Konten und Spielstände waren synthetisch. Einzelne SQL-Szenarien
setzen die Frist gezielt in die Vergangenheit. Browser- und
Scheduler-Tests prüfen real ablaufende Fristen.

| Prüfung | Umfang |
| --- | --- |
| Normale Tische | Je vier Runden an den fünf Tischen mit 5, 10, 20, 50 und 100 Token Einsatz. Die Gebührensummen waren 1, 2, 4, 10 und 20 Token. Tische 1/2 und 3/4 liefen paarweise parallel. |
| Rechtzeitig und verspätet | Falsche und verspätete Züge abgelehnt. Stärkstes automatisch aufgedecktes Pack ausgeschlossen. Ein einzelner rechtzeitiger Spieler erhält den Rundengewinn. |
| Verwarnung und Rückmeldung | Verwarnungen 1 bis 4, Frist von 60 Sekunden, Bestätigung und Fortbestand des Sitzes. |
| Ersatzplätze | Wiederholte Vormerkung, zu geringes Guthaben, drei Interessenten, zwei freie Plätze, keine Doppelbuchung und Freigabe ohne Bewerber. Einladungen bleiben danach möglich. |
| Vollständiger Abbruch | Der vorausgegangene Gewinn von 19 Token bleibt bestehen. Der offene Topf von 60 Token wird einmalig als Abbruchgebühr geführt. Alle vier Plätze werden frei. |
| Vier-Browser-Test | Farben, Tick- und Warnton, Neuladen und kurze Offline-Phase bei unveränderter Frist, vierte Verwarnung, rechtzeitige Rückmeldung und automatische Sperre sowie Freigabe der Einladungselemente. Der persische Spielername erschien im Willkommensgruß. |
| Server ohne Browser | pg_cron 1.6.8 ersetzte den alten Sortierauftrag durch den neuen Sekundentakt. Eine unbeaufsichtigte Hand an Tisch 5 lief über vier echte Fristen bis zum Abbruch. Genau ein Beleg über 400 Token wurde geschrieben. |
| Alle vier Browser geschlossen | Nach vier echten Fristen am 5-Token-Tisch wurde der Topf von 20 Token einmalig verbucht. Alle Sitze waren frei, die Kontostände stimmten mit dem Stand vor dem Abbruch überein. |
| Training | Die drei Kombinationen 1+3, 2+2 und 3+1 bestanden den Browserlauf mit Wiederverbindung, 90-Sekunden-Sortierung, regulären Packs, Vierling und Spielen am Gewinnlimit. |
| Musik | In WebKit wurden Zustimmung, Lautstärkeregelung, Pausen bei Video und am Tisch sowie die Fortsetzung in der Lobby geprüft. |
| Konten und Nebenfunktionen | Bestehende Konten, Guthaben, Zusatzdaten, Administratorrechte, Bonusbuchungen und Glücksrad-Wartezeiten per SQL-Bestandsregression geprüft. |
| Geräte | Desktop-Chromium und WebKit im iPhone-Bildschirmprofil. Native Windows-, Android- und iPhone-Geräte standen nicht zur Verfügung. |

### Wiederholung

**tests/aufdeckfristen/datenbank.sql** erwartet eine isolierte Datenbank
mit allen Migrationen und rollt seine Testdaten zurück.
**tests/aufdeckfristen/browser.mjs** erwartet freie Testtische,
playwright-core, lokale Auth- und PostgREST-Dienste und den lokalen
Produktionsbuild. CHARWALI_TEST_API und CHARWALI_TEST_APP müssen
auf 127.0.0.1 zeigen. CHARWALI_TEST_DB_CONTAINER und optional
CHARWALI_TEST_DB_NAME bezeichnen die Testdatenbank.
CHARWALI_TEST_SERVICE_KEY ist der lokale Auth-Admin-Schlüssel.
CHARWALI_TEST_WEBKIT=1 verwendet zusätzlich WebKit.
Der Test startet einen vom Browser separaten lokalen Worker.

Kein Merge in main, kein Deployment und keine Änderungen an der
Online-Datenbank.
