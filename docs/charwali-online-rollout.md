# Charwali-Neu · Update von 31 auf 33 Migrationen

Für den aktuellen Stand nur Charwali-Lesecheck.ps1 verwenden. Der Lesecheck liest in einer READ ONLY-Transaktion die exakte Versionsliste und Prüfsummen von Konten, Profilen und Guthaben. Er endet mit ROLLBACK. Danach erstellt pg_dump ein neues lokales Archiv. Die Prüfung mit pg_restore liest das Archiv ohne Rückschreiben. Die bisherige Sicherung bleibt erhalten.

Erst nach separater Produktionsfreigabe und bei pausierten Schreibzugriffen ist Start-CharwaliOnlineWartung.ps1 vorgesehen. Dieser Windows-Einstieg nutzt Docker, das bisherige geprüfte Archiv und eine neue Sicherung. Er ruft UpdateVorpruefung und Update31 auf. Unter Sperre werden die 31 Versionsnummern und die Bestandsprüfsummen nochmals verglichen. Nur 202612110001 und 202612120001 werden in einer Transaktion angewandt und protokolliert. Der Abschluss verlangt 33 Einträge, unveränderte Bestandsprüfsummen und die Version 2026-12-13-v2. Bei Abweichungen abbrechen und Ursache klären. Keine Einträge entfernen und keine Erstinstallation starten.

Die Phasen RolloutVorpruefung und Migrieren sind ausschließlich für unversionierte Altbestände. Die frühere Anleitung ist archiviert. Kein automatischer Merge oder Frontend-Rollout.
