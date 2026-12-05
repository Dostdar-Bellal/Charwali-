# CHARWALI · Trainingsmodus und Länderflaggen

## Ursache und Korrektur

Am Spieltisch wurden die Sitzdaten ohne Ländercode geladen. Die Spielehalle
las den Code aus dem eigenen Profil, wandelte ihn aber in ein Emoji um.
Die Darstellung dieser Emoji-Kombination hängt von der Schrift und dem
Betriebssystem ab.

Die Anzeige verwendet jetzt lokal ausgelieferte SVG-Dateien aus dem
MIT-lizenzierten Paket `flag-icons`. Alle 250 angebotenen Codes nach
ISO 3166-1 einschließlich Kosovo (`XK`) haben eine SVG-Datei und einen
deutschen Ländernamen. Die Flagge und der Name erscheinen im eigenen Profil
in der Spielehalle, in der Sitzvorschau und neben dem Namen am Spieltisch.
Das Länderfeld im Profil zeigt eine Vorschau der Auswahl. Die Tischansicht
liest das Land aus dem jeweiligen Profil über eine authentifizierte Abfrage
und aktualisiert es mit dem nächsten Datenabruf. Spielernamen stehen in
`bdi dir="auto"`. Der vorhandene Noto-Font unterstützt arabische und
persische Zeichen. Die bestehende Sperre für Profiländerungen während
einer Sitzbelegung am normalen Tisch gilt weiterhin.

## Training und Buchung

Ein Trainingsraum startet automatisch, sobald alle gewählten echten Spieler
verbunden sind. Bei zwei oder drei echten Spielern lädt der Ersteller die
anderen mit dem Raumcode ein. Die Computerplätze sind gekennzeichnet und
haben keine Benutzerkonten. Sie sortieren nur ihre eigenen Karten. Der Server
verwendet das vorhandene Deck und die vorhandene Packwertung. Er zieht den
ersten Kartengeber nach Kartenrang mit Stechen bei Gleichstand. Der Gewinner
der vierten Runde oder des Vierlings wird Kartengeber der nächsten Hand.

Der Server bestimmt den Ablauf der 90 Sekunden ab dem Ende der Austeilung.
Er speichert gültige Entwürfe während des Sortierens und gibt pro Sitzung nur
die eigenen noch verdeckten Karten zurück. Bei Ablauf vervollständigt er
nicht abgegebene Hände, erhält gültige vollständige Packs sowie die Karten
aus begonnenen Packs, ordnet die Packs nach Stärke und lässt die überzählige
Karte aus den gewerteten Packs. Anschließend beginnt die Aufdeckphase.
Eine Aktualisierung des Browsers lädt dieselbe Raum- und Hand-ID sowie den
zuletzt vom Server gespeicherten Entwurf.

Das Training kostet 0 Token. Ein Packgewinn zahlt bis zu 1 Token aus, ein
Vierling bis zu 2 Token. Hat ein Konto noch genau 1 Token bis zur Obergrenze
verfügbar, zahlt ein Vierling 1 Token aus. Die Grenze bezieht sich auf die
jeweils letzten 24 Stunden. Auch nach Ausschöpfung bleiben Teilnahme und
Fortsetzung möglich. Computer gewinnen Packs, erhalten aber keine Token.
Sämtliche echten Gutschriften erfolgen zusammen mit dem Gewinnbeleg und
dem Rundenfortschritt in einer PostgreSQL-Transaktion. Raum- und Kontosperren,
eine Hand- und Rundennummer als eindeutiger Buchungsschlüssel sowie die
Zugreihenfolge und Revision sichern Wiederholungen und parallele Anfragen ab.
Die Trainingsbuchung schreibt ausschließlich den Tokenwert und den
Änderungszeitpunkt des tatsächlichen Empfängers fort. Das normale Spiel
verwendet weiterhin seine eigene Abrechnung mit 5 % Gebühr.

## Lokale Testergebnisse

Ausgeführt mit PostgreSQL 16, PostgREST 12.2, GoTrue 2.177 und der lokalen
Vite-Produktionsversion. Die Browserläufe verwendeten Chromium 156 und
WebKit 27.2 im iPhone-Bildschirmprofil. Alle Konten, Startguthaben, Testhände und Belege
waren synthetisch. Einzelne Deckverteilungen und historische Trainingsbelege
wurden für reproduzierbare Randfälle direkt in der isolierten Testdatenbank
vorbereitet.

| Prüfung | Beobachtung |
| --- | --- |
| 1 echter Spieler und 3 Computer | Teilnahme mit 0 Token. Die volle Sortierfrist von 90 Sekunden abgewartet. Der Server vervollständigte den Entwurf und übernahm ein zuvor abgeschlossenes Pack. Die Hand lief über vier Runden bis zur Auswertung. Rückkehr in die Lobby geprüft. |
| 2 echte Spieler und 2 Computer | Einladung, getrennte Sitzungen und reguläre Packrunden geprüft. Der Gewinner am 10-Token-Limit erhielt 0 Token und konnte eine neue Hand beginnen. |
| 3 echte Spieler und 1 Computer | Ein echter Spieler gewann mit einem Vierling 2 Token. Der Server erzeugte bei der Fortsetzung eine neue Hand mit dem Gewinner als Kartengeber. |
| Aktualisierung des Browsers | Dieselbe Hand, dieselbe Sortierfrist und gespeicherter Packentwurf nach Reload. Erneuter Reload nach Spielabschluss ließ die Buchungen unverändert. |
| Parallele Aufdeckung | Zwei gleichzeitige Anfragen für den vierten Aufdeckzug mit derselben Revision ergaben genau einen erfolgreichen Zug und einen Buchungsbeleg. |
| Gleitende 24-Stunden-Grenze | SQL-Test prüfte 1 und 2 Token, wiederholte Buchung, Teilgutschrift von 1 Token bei einem Vierling, 0 über der Grenze und erneut verfügbaren Spielraum nach Ablauf eines älteren Gewinns. |
| Karten und Rechte | Abgelehnte fremde und doppelte Karten. Anonyme Sitzungen können keine der neuen RPCs aufrufen. Authentifizierte Sitzungen können weder die privaten Trainingstabellen lesen noch den internen Buchungshelfer aufrufen. |
| Länder und Schrift | 250 SVG-Dateien und Ländernamen geprüft. Iran-SVG in der Spielehalle, automatischer Wechsel zu Afghanistan ohne Reload, Afghanistan-SVG am normalen Tisch, Länder am Trainingstisch sowie persische und arabische RTL-Namen geprüft. Ukrainische Schrift war im dritten Trainingsraum beteiligt. |
| Konten und Bonusfunktionen | Die SQL-Bestandsregression prüfte erhaltene Konten, Guthaben, Zusatzdaten, Administratorrechte, bestehende Glücksrad-Wartezeiten, bereits verbuchte Boni und parallele Bonusanfragen. Die Werbefunktionen blieben deaktiviert. |

Der gesonderte Mehrbrowserlauf für das normale Spiel prüfte die fünf Tische,
Anmeldung, Tischbeitritt, Geberziehung, Austeilen, Sortieren, vier Packrunden,
Auszahlung, Kartengeber und Endguthaben. Die Tischpaare 1/2 und 3/4 liefen
parallel mit getrennten Konten und Töpfen.

| Tisch | Einsatz | Topf | Gebühr (5 %) | Netto gesamt |
| --- | ---: | ---: | ---: | ---: |
| 1 | 5 | 20 | 1 | 19 |
| 2 | 10 | 40 | 2 | 38 |
| 3 | 20 | 80 | 4 | 76 |
| 4 | 50 | 200 | 10 | 190 |
| 5 | 100 | 400 | 20 | 380 |

## Wiederholung und Migrationen

Nach dem vorhandenen Profilstand sind diese separaten Migrationen in
numerischer Reihenfolge erforderlich.

1. `202612050002_charwali_tischlaender.sql` ergänzt die Länderabfrage für
   bereits sichtbare Sitze.
2. `202612050003_charwali_training.sql` legt private Trainingsräume, Sitze,
   Gewinnbelege und die authentifizierte Trainings-RPC an.

Die Ausführung der beiden Migrationen legt keine Benutzer an und ändert
keine bestehenden Konto-, Guthaben-, Administrator-, Bonus- oder
Glücksradzeilen. Sie ersetzt keine Abrechnungsfunktion des normalen Spiels.

Für die isolierte Wiederholung zuerst das synthetische Basisschema und
die versionierten Migrationen anwenden. Den SQL-Test
`tests/training/datenbank.sql` anschließend mit `psql -v ON_ERROR_STOP=1`
in dieser Datenbank ausführen. Er rollt seine Testdaten zurück.
`tests/training/browser.mjs` benötigt `playwright-core`, Chromium,
GoTrue und PostgREST, lokale URLs in `CHARWALI_TEST_API` und
`CHARWALI_TEST_APP` (beide mit `127.0.0.1`), den lokalen Auth-Admin-Schlüssel
in `CHARWALI_TEST_SERVICE_KEY` und den isolierten PostgreSQL-Container in
`CHARWALI_TEST_DB_CONTAINER`. `CHARWALI_TEST_WEBKIT=1` verwendet zusätzlich
WebKit für das iPhone-Bildschirmprofil. Der Test erzeugt temporäre Konten und
lässt die Testdaten zur Auswertung im isolierten Container. Für die
Fünf-Tische-Regression gelten die Voraussetzungen im bisherigen
Gebührentestbericht. Der Bestands- und Bonuslauf liegt in
`tests/lobby/datenbank-regression.sh`.

## Grenzen der Prüfung

Die Bildschirmprofile für Desktop, Pixel und iPhone wurden auf Linux
geprüft. Native Tests unter Windows, auf einem Android-Gerät und auf einem
physischen iPhone stehen aus. Die Sortierfrist bleibt auch ohne Verbindung
verbindlich. Wenn alle Browser offline sind, wird der fällige Übergang
beim nächsten Abruf verarbeitet. Eine menschliche Aufdeckung wartet
weiterhin auf den Spieler am Zug.

Der Produktionsbuild war erfolgreich. Vite meldet den üblichen
Größenhinweis für das Hauptbundle. Oxlint meldet Warnungen, darunter den
Hinweis zur einmaligen Übernahme des serverseitigen Kartenentwurfs in den
bearbeitbaren React-Zustand.

Die Tests liefen gegen lokale Dienste. Es gab keinen Merge in `main`,
kein Deployment und keinen Zugriff auf die produktive Supabase-Datenbank.
