# Charwali · Tischbelegung und Sortierphase

## Befund

Der bisherige Client speicherte den betretenen Tisch ausschließlich im React-Zustand. Beim Neuladen startete die App in der Lobby, obwohl Supabase den Sitz, die Karten und den Einsatz derselben Hand weiterhin gespeichert hatte. Nach dem erneuten Kartenladen berechnete der Client die Sortierfrist als aktuelle Browserzeit plus 90 Sekunden. Damit begann die Anzeige beim Wiedereinstieg erneut.

Die App merkt sich jetzt den Tisch pro Anmeldung im Sitzungsspeicher. Beim Neuladen prüft sie den Sitz in Supabase und öffnet den Tisch direkt, ohne den Beitritts-RPC aufzurufen. Die Sortieruhr verwendet das gespeicherte `sortier_ende` und bleibt bei null stehen. Bei älteren Spielständen ohne Endzeit kann sie aus dem gespeicherten Sortier- oder Verteilbeginn berechnet werden. Karten lassen sich bei null weiter manuell sortieren und speichern. Auf dem Server gespeicherte Packs bleiben erhalten. Noch nicht abgeschickte Packänderungen liegen im Arbeitsspeicher des Browsers.

Der ursprüngliche Vorfall mit Nasir60 und Bellal konnte mangels Browser- und Serverprotokollen aus deren Sitzung keinem konkreten Auslöser zugeordnet werden. Ein Seitenreload erklärt den Verlust der Tischansicht im bisherigen Client. Die SQL-Bereinigung des Branches gibt Plätze während einer laufenden Sortierung nicht frei.

## Lokale Testumgebung

Vier getrennte Chromium-Kontexte mit synthetischen Konten, eine zusätzliche Lobbyseite bei 360 CSS-Pixeln und eine isolierte Datenbank mit PostgreSQL 16, GoTrue, PostgREST und Supabase Realtime. Das Basisschema aus `tests/gebuehren/basisschema.sql` wurde mit allen regulären Migrationen aufgebaut. Die fünf Tische wurden als freie Testtische angelegt und für den Test waren alle fünf auswählbar. `tests/gebuehren/standardkarten.sql` stellt eine Verteilung ohne Vierling sicher.

Der Test `node tests/tischbelegung/vier-browser.mjs` benötigt Chromium, `playwright-core`, einen frischen lokalen Spielstand und die Umgebungsvariablen `CHARWALI_TEST_API`, `CHARWALI_TEST_APP`, `CHARWALI_TEST_SERVICE_KEY` und `CHARWALI_TEST_DB_CONTAINER`. Die erste Variable zeigt auf den lokalen Supabase-Endpunkt mit Auth, REST und Realtime. Beide URLs müssen auf `127.0.0.1` zeigen. Der Browserpfad lässt sich über `CHARWALI_TEST_CHROMIUM` setzen.

## Prüfumfang

- Tisch 1 bis 5 mit den Stufen Frei, 1/4, 2/4, 3/4 und Besetzt. An Tisch 2 bis 5 wurden auch alle Stufen beim Verlassen geprüft. Die mobile Lobbyseite erhielt die Änderungen über Realtime bei deaktiviertem Polling.
- Beide Überschriften auf den berechneten Goldton geprüft.
- Tisch 1 mit vier Spielern. Ein Browser lud die Seite mit automatischer Rückkehr neu, ein weiterer trat nach Löschen der gespeicherten Tischwahl manuell bei. Karten, Salden, Hand-ID, Topf und Sortierfrist wurden vor und nach dem Wiedereinstieg verglichen.
- Eine separate SQL-Prüfung setzte die vier Lebenszeichen während der laufenden Hand testweise zwei Minuten zurück. Die Tischbereinigung räumte keinen Sitz. Die Prüfung wurde zurückgerollt.
- Nach den vollen 90 Sekunden sortierten und speicherten alle vier Spieler ihre Packs. Die Hand wechselte anschließend zur ersten Runde.
- Es wurden ausschließlich synthetische Daten verwendet. Die Änderungen enthalten keine Migration und keinen Schreibzugriff auf die Online-Datenbank.

Die Belegung zeigt nach Anmeldung die von Supabase belegten Sitze. Der Client aktualisiert sie nach Datenbankereignissen und fragt bei einer unterbrochenen Realtime-Verbindung weiterhin regelmäßig ab. Vor dem ersten erfolgreichen Ladevorgang steht ein Strich anstelle einer Belegungszahl.

Der Produktionsbuild mit dem unveränderten Lockfile und der gezielte Lintlauf für die geänderte App und den Browsertest waren erfolgreich. Die vorhandene SQL-Regression bestätigte die Gebührenabrechnung, die 12-Stunden-Wartezeit und den Erhalt der bereits eingelösten Videobelohnung an synthetischen Bestandsdaten.
