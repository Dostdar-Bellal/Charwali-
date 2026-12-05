# CHARWALI · Vierling, Tischeinladungen, Sortierfrist und Lobbymusik

## Verhalten

- Im Training zahlt ein Vierling bis zu 4 Token aus. Ein regulärer Packgewinn
  zahlt bis zu 1 Token aus. Hat ein Konto noch 2 Token im rollierenden
  24-Stunden-Fenster frei, erhält es für den Vierling genau 2. Nach 10 Token
  kann es kostenlos weiterspielen. Die bestehende Sperre für das Tokenkonto
  und der eindeutige Gewinnbeleg pro Hand und Runde sichern Wiederholungen ab.
- Ein Vierling in Pack 1 genügt an normalen Tischen und im Training. Nach
  „9 Restkarten ablegen“ kann der Spieler ihn abgeben. Bei Fristablauf
  erledigt der Server die Ablage. Beim Aufdecken gelten weiterhin die
  vorhandene Wertung und die Regel für den nächsten Kartengeber.
- An allen fünf normalen Tischen kann ein sitzender Spieler zwischen Händen
  einen Link mit Code für bis zu drei freie Plätze erzeugen. Der Code führt
  nach der Anmeldung zur Tischvorschau mit Einsatz und offenen Plätzen.
  Die Reservierung hält Tischkapazität fünf Minuten frei und zählt in der
  Lobby getrennt von belegten Sitzen. Bei Ablauf und bei Austritt des
  Gastgebers wird die verbleibende Kapazität freigegeben. Einladungen und
  Beitritt buchen keine Token. Die Bereitschaftsprüfung verlangt wie bisher
  vier tatsächlich sitzende und bereite Spieler.
- Die 90 Sekunden am normalen Tisch beginnen nach der Austeilanimation.
  Der Server speichert die Frist und die Kartenentwürfe. Er ergänzt bei Ablauf
  die unvollständigen Packs, behält vollständige Packs an ihrer Position und
  legt übrige Karten ab. Bei Ergänzungen bevorzugt er die Stärkereihenfolge.
  Wenn die Kombinationen aus den verbleibenden Karten diese Reihenfolge
  nicht zulassen, bleiben die vom Spieler fertig gebildeten Packs an ihrer
  Position. Danach beginnt die Aufdeckphase mit der üblichen Zugreihenfolge.
  Die Frist gilt unabhängig von der Client-Uhr und von einem Reload.
- Die Hintergrundmusik ist beim ersten Besuch aus. Lautstärke und Einwilligung
  sind im Browserspeicher nach Konto getrennt. Musik pausiert bei Tischbeitritt,
  beim Informationsvideo und bei einem ausgeblendeten Tab. Sie läuft in der
  Lobby weiter, sofern der Browser bereits Tonausgabe erlaubt. Bei einer
  Autoplay-Sperre kann der Spieler sie mit „Hintergrundmusik starten“
  wieder freigeben. Die Musik verwendet eine einzige Schleifenquelle pro
  Wiedergabe. Browser mit Web Locks koordinieren sie zusätzlich tabübergreifend.
  Karten- und Glücksradtöne verwenden ihre eigenen Audiopfade.

## Musikdatei und Herkunft

`src/assets/lobbymusik.mp3` ist eine für CHARWALI eigens erzeugte
Instrumentalschleife von etwa 50 Sekunden bei 76 BPM. Die Komposition
verwendet 16 Takte mit einer synthetisch erzeugten Klaviermelodie, einem
gezupften Gitarrenarpeggio, weichem Bassimpuls und einem leisen Bürstenrhythmus.
Alle Stimmen wurden aus Sinusschwingungen und prozedural erzeugtem Rauschen
berechnet. Die Datei enthält keine übernommenen Aufnahmen, Samples,
fertigen Loops oder Musikdrittanbieter. Es bestehen keine
Drittlizenzbedingungen für die weltweite kommerzielle Nutzung dieser Datei
in CHARWALI.

Der Mix wurde am Schleifenübergang zirkulär gerendert. Der Browser
wiederholt die decodierte Schleife über Web Audio. Die Datei ist MP3
(Stereo, 44,1 kHz, 96 kbit/s) und wird mit der App ausgeliefert.

## Migrationen

Die Migrationen in dieser Reihenfolge auf einen Stand mit dem bereits
installierten Trainingsmodus anwenden.

1. `202612050004_charwali_trainingsvierling.sql` erweitert den erlaubten
   Einzelgewinn und die Verarbeitung eines alleinstehenden Vierlings.
2. `202612050005_charwali_tischeinladungen.sql` ergänzt private
   Reservierungen, Einlösungen und die Belegungs-RPC.
3. `202612050006_charwali_sortierfrist.sql` ergänzt private Entwürfe und
   die serverseitige Fertigstellung.

Wenn `pg_cron` bei Ausführung der dritten Migration verfügbar ist, wird der
Auftrag `charwali-sortierfristen` im Fünf-Sekunden-Takt registriert. So
werden auch Hände ohne verbundene Browser fortgeführt. Ohne Scheduler
löst der nächste Abruf eines Sitzspielers den fälligen Übergang aus. In
beiden Fällen nimmt der Server ab Fristablauf keine Entwürfe mehr an.
Die Migrationen ändern keine bestehenden Konto-, Administrator- oder
Bonuszeilen. Die fünf normalen Tische rechnen weiterhin 5 % Gebühr ab.

## Lokale Prüfungen

Chromium 156, WebKit 27.2 im iPhone-Bildschirmprofil, PostgreSQL 16,
PostgREST 12.2, GoTrue 2.177 und der lokale Vite-Produktionsbuild.
Testkonten, Spielstände und kontrollierte Deckverteilungen lagen
ausschließlich in isolierten Testdatenbanken.

- Die SQL-Tests in `tests/training/datenbank.sql` prüfen 4 Token für den
  Vierling, 1 für ein normales Pack, Kürzung auf 2, null am Limit sowie
  erneuten Spielraum nach Ablauf alter Buchungen. Wiederholung desselben
  Belegs erhöht das Guthaben nur einmal.
- `tests/tischfunktionen/datenbank.sql` prüft Reservierung, fehlenden Zugriff
  ohne Einladung, erneute Einlösung ohne zusätzlichen Platz,
  Kapazitätsfreigabe nach Ablauf, unveränderte Guthaben, Schutz der internen
  RPCs und Verarbeitung einer abgelaufenen Hand über den Serverauftrag.
- `tests/training/browser.mjs` prüft die drei Trainingsbesetzungen
  einschließlich „9 Restkarten ablegen“, den Vierling mit 4 Token und das
  Weiterspielen am Limit. Der Test umfasst auch den normalen Packgewinn und
  parallele Aufdeckanfragen.
- `tests/tischfunktionen/browser.mjs` verwendet echte Testanmeldungen,
  Einladungslink und Code, parallele Einlösung des letzten reservierten
  Platzes und einen kompletten Sortierablauf von 90 Sekunden. Der Musiktest
  prüft Ablehnung und Speicherung, Lautstärke, Pause während des Videos und
  am Tisch, Fortsetzung in der Lobby und Abschalten.
- Die SQL-Bestandsregression prüft erhaltene Konten, Guthaben,
  Administratorrechte, Glücksrad-Wartezeiten, Bonuszeilen und die
  vorhandene Gebührenberechnung. Die Browsertests der fünf normalen
  Tische prüfen die Auszahlungen und Guthaben pro Tisch.

Die Tests erwarten eine isolierte Instanz mit den versionierten
Migrationen, freien Testtischen, `playwright-core` und Chromium.
`CHARWALI_TEST_API` und `CHARWALI_TEST_APP` müssen lokale URLs mit
`127.0.0.1` sein. `CHARWALI_TEST_SERVICE_KEY` ist der lokale
Auth-Admin-Schlüssel und `CHARWALI_TEST_DB_CONTAINER` der Testcontainer.
`CHARWALI_TEST_WEBKIT=1` aktiviert WebKit für das iPhone-Bildschirmprofil.
Auf physischen Android- und iPhone-Geräten sowie unter Windows wurden
keine nativen Tests ausgeführt. Die Testdatenbank hatte kein `pg_cron`.
Der SQL-Test führte dieselbe Worker-Funktion direkt aus.

Es gab keinen Merge in `main`, kein Deployment und keinen Zugriff auf die
produktive Supabase-Datenbank.
