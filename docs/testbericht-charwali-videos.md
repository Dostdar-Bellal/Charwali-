# Testbericht · CHARWALI-Videos

Geprüft auf `codex/charwali-tischfreigabe`, ausgehend von `1bcbf72`.

| Datei | Dauer und Format | Bild | Ton |
| --- | --- | --- | --- |
| [Informationsvideo](../public/charwali-infovideo-45s.mp4) | 45,000 s · 1920 × 1080 | H.264 · 30 fps · 1.350 Frames | AAC · 48 kHz · Stereo · −17,44 LUFS · −1,37 dBTP |
| [Werbespot](werbung/charwali-werbespot-15s.mp4) | 15,000 s · 1080 × 1920 | H.264 · 30 fps · 450 Frames | AAC · 48 kHz · Stereo · −18,35 LUFS · −1,53 dBTP |

## Bild und Ton

- Beide fertigen Videos in Chromium mit aktivem Ton von Sekunde null bis zum Ende abgespielt. Nach dem Start gab es keine Pufferunterbrechung. Die Audio-Signalmessung erfasste in allen 221 Stichproben des Informationsvideos und in allen 72 Stichproben des Werbespots ein Signal.

- Beide MP4s mit FFprobe vermessen und mit FFmpeg über die volle Laufzeit mit Bild und Ton fehlerfrei dekodiert. Die Musiktitel sind original synthetisierte Instrumentalspuren mit Sitar-Klangfarbe und Pop-Arrangement beziehungsweise EDM.
- Szenen anhand von Einzelbildern aus allen Abschnitten geprüft. Das offizielle Logo aus der gelieferten PNG-Datei wurde am Anfang und Ende vollständig im Seitenverhältnis 1:1 platziert. Es wurde für die Animation proportional skaliert.
- Spieloberfläche lokal in Chromium aus der echten CHARWALI-Anwendung aufgenommen. Lobby, Einsatzstufen, Verteilung, Sortierung, vier Runden, Gewinner und Glücksrad wurden mit synthetischen Konten und nachgestellten Spielständen aufgenommen. Guthaben und Länderkennzeichen wurden für die Aufnahme ausgeblendet. Zu sehen sind Einsatzstufen und Felder des Token-Glücksrads. Die Clips enthalten keine echten Spielernamen, privaten Daten, Browseradressen, QR-Codes oder Echtgeldversprechen.
- Die Szenenfolge entspricht den vorgegebenen Zeitfenstern. Die deutsche Texteinblendung nennt die kostenlose Registrierung mit 100 Start-Token und den Zwölf-Stunden-Takt. Beide Videos enden mit „Dein Spiel. Deine Strategie. Dein Glück.“

## Integration und Guthabenschutz

- Die separate Migration `202612060007_charwali_infovideo_45s.sql` verwendet vier Abschnitte mit insgesamt mindestens 45 Sekunden. Vorher unvollständige Wiedergaben beginnen von vorn. Eine bereits erreichte Freischaltung bleibt verwendbar. Bereits gutgeschriebene Gewinne bleiben mit Gewinnwert und Buchungszeitpunkt gespeichert. Der alte Endpunkt akzeptiert nach der Migration keine Fortschrittsmeldungen mehr von angemeldeten Spielern.
- Lokaler PostgreSQL-16-Test in einem Container ohne Netzwerk und ohne veröffentlichte Ports bestanden. Geprüft wurden Altbestand, Zeitgrenze, übersprungene Abschnitte, Kontoabgrenzung, unveränderte Bestandsguthaben, Rückabwicklung bei fehlgeschlagener Gutschrift sowie gleichzeitige Video- und Freidrehs. Die bestehende Gebührenregression war erfolgreich.
- Im Chromium-Integrationstest am fertigen Informationsvideo blieb der Bonus nach einem Sprung ans Ende gesperrt. Die vollständige Wiedergabe schaltete den Dreh frei. Ein Seitenreload erhielt die Freischaltung und anschließend die gespeicherte Einlösung.
- Der Werbespot liegt separat im Dokumentationsverzeichnis. Der Browser-Build liefert das Informationsvideo und dessen Vorschaubild aus.
- Vercel-Deployments für diesen Branch sind in der bestehenden Projektkonfiguration deaktiviert. Die Migration wurde ausschließlich in der lokalen Testdatenbank ausgeführt.
