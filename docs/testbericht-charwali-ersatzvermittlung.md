# Testbericht zur automatischen Ersatzvermittlung

- **Datum** 5. Dezember 2026
- **Zweig** `codex/charwali-tischfreigabe`
- **Ausgangsstand** `03870405156f925053cd60975915779c23da1e32`

## Befund und Korrektur

Die Oberfläche leitete die Meldungsbestätigung zuvor allein aus dem Fehlen eines Transportfehlers ab. Jetzt bestätigt sie die Vormerkung anhand der Meldungsnummer aus der gespeicherten Zeile. Bei einer Wiederholung für dieselbe Hand bleibt die ursprüngliche Reihenfolge erhalten. Die Lobby zeigt den Wartestatus auch nach Ende des Meldefensters an, solange die Zuteilung aussteht.

Bei einer parallel gesperrten ersten Ersatzperson konnte der Server im Ausgangsstand bereits einen freien Sitz veröffentlichen. Das wurde mit zwei Datenbankverbindungen reproduziert. Jetzt wird dieser Vermittlungsversuch vollständig zurückgerollt und in gleicher Reihenfolge wiederholt. Ein zwischenzeitlicher normaler Beitritt oder Einladungsbeitritt kann der laufenden Ersatzvergabe nicht zuvorkommen. Der Wechsel erfolgt erst bei abgelaufener Rückmeldefrist und abgerechnetem Spiel. Die Lobby nutzt die serverseitig bestätigte Zuteilung zum Öffnen des Spieltischs.

Die gemeldeten null Einträge des ursprünglichen Windows-Tests ließen sich in der lokalen Testumgebung nicht nachweisen. Die damalige Datenbank und Serverantwort wurden im Rahmen dieser Prüfung nicht abgerufen.

Profilfotos waren bisher im Browser unter einer Sitzposition gespeichert. Neue Fotos sind im Serverprofil mit der Konto-ID verknüpft. Am normalen Tisch werden sie anhand derselben ID angezeigt. Alte lokale Fotos lassen sich keinem Konto sicher zuordnen und müssen einmal neu hochgeladen werden.

## Ergebnisse

| Prüfung | Ergebnis |
| --- | --- |
| Fünf unabhängige Browser-Sitzungen | Vier belegte Sitze und ein wartendes Konto. Die vierte Verwarnung entstand durch eine real abgelaufene Aufdeckfrist. Die Ersatzmeldung war serverseitig als `wartet` gespeichert und in der Lobby sichtbar. |
| Automatische Sitzplatzübernahme | Die Hand wurde abgerechnet. Nach Ablauf der realen 60 Sekunden kehrte der bisherige Spieler in die Lobby zurück. Der Ersatzspieler erhielt dessen Sitz und sah automatisch den Spieltisch. Die drei übrigen Sitze blieben belegt. Es gab keinen weiteren Klick im Ersatzbrowser. |
| Guthaben und Gebühren | Bei Vormerkung, Übernahme und Bereitschaft blieb das Guthaben des Ersatzkontos bei 200 Token. Beim nächsten Austeilen wurden einmalig 5 Token abgebucht. Der Gebührenbeleg der abgeschlossenen Hand blieb identisch. |
| Reihenfolge und Wiederholung | Drei Interessenten und zwei freie Sitze im SQL-Test. Die ersten beiden erhielten die Sitze in Meldereihenfolge. Eine wiederholte Meldung behielt ihre Nummer. Eine neue Meldung nach Fristablauf wurde abgelehnt. Mit offenem Topf wurde kein Sitz freigegeben. |
| Parallel gesperrtes Ersatzkonto | Bei gesperrtem erstem Konto behielt der bisherige Spieler seinen Sitz. Sobald die Sperre aufgehoben war, erhielt das erste Konto den Sitz. |
| Profilfoto | Upload in einem Konto, erneute Anmeldung in einem frischen mobilen Browserprofil und Darstellung desselben Fotos am richtigen Sitz bei einem Mitspieler. In den Profilen der vier übrigen Testkonten war kein Foto gespeichert. Der Server wies ein nicht zugelassenes Bildformat ab. |
| Bestand und weitere Regeln | Synthetisches Bestandskonto, Profil, vollständiger Spielstand und vorhandener Gebührenbeleg vor und nach den beiden Migrationen identisch. SQL-Regressionen für Aufdeckfristen, Gebühren, Bestandsprofil, Bonuswartezeiten, Einladungen, Sortierfristen und Training bestanden. Browserprüfungen für rechtzeitige Rückmeldung, Einladungen und Spielabbruch ohne verbundene Sitzspieler bestanden. |
| Build und Lint | Beide Befehle erfolgreich. Vite meldet den großen Bundle-Chunk. Oxlint meldet bestehende Warnungen. |

## Umgebung und Wiederholung

Chromium 156 unter Linux mit fünf getrennten Chromium-Kontexten und fünf synthetischen Konten. Für den Gerätewechsel wurde ein weiterer frischer Kontext mit mobilem Bildschirmprofil verwendet. Die Authentifizierung lief über GoTrue 2.199, die RPCs über PostgREST 14.1 und eine isolierte PostgreSQL-19-Betadatenbank. Ein lokaler Testprozess rief dieselbe Fristenfunktion auf, die im Betrieb von pg_cron eingeplant wird. Der Browserlauf nutzte die Abfrage im Zeitintervall zur Synchronisierung. Ein nativer Windows-Lauf war in dieser Umgebung nicht verfügbar.

`tests/aufdeckfristen/datenbank.sql` prüft die SQL-Szenarien in einer Transaktion und rollt die Testdaten zurück. `tests/aufdeckfristen/browser.mjs` benötigt freie Plätze an Tisch 1, einen lokalen Produktionsbuild, lokale Auth- und PostgREST-Dienste sowie die in der Datei angeführten Testvariablen. Beide neuen Migrationen müssen in der isolierten Testdatenbank angewendet sein. Der Browserlauf verwendet gezielt vorbereitete Spielstände, sodass die vierte Verwarnung in der letzten Runde und die anschließende Rückmeldefrist in Echtzeit geprüft werden können.

Kein Merge in `main`, kein Deployment und keine Änderungen an der Online-Datenbank.
