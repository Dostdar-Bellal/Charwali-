# Testbericht zur CHARWALI-Anmeldung mit drei Feldern

Stand 8. Dezember 2026. Zielbranch `codex/charwali-tischfreigabe`.

## Ursache und Korrektur

Im Stand `3171519` enthielt das Formular Spielername, E-Mail und Passwort. Supabase Auth verwendete bereits E-Mail und Passwort. Der Name wurde bei der Anmeldung jedoch nicht gegen das Profil abgeglichen. In `cd061c4` wurde das Namensfeld auf die Registrierung beschränkt. Wenn nach Anmeldung kein Profil vorlag, zeigte die Spielehalle den Ersatztext „Spieler“.

Beide Formulare enthalten wieder die drei Pflichtfelder. Der Browser kann das Passwort weiterhin automatisch ausfüllen. Die App speichert lokal den letzten bestätigten Spielernamen und den Anmeldezeitpunkt. Für die Anmeldung wird zuerst Supabase Auth mit E-Mail und Passwort verwendet. Die Sitzung wird erst dann dauerhaft im aktuellen Tab eingerichtet, wenn der eingegebene Name mit dem Profil der bestätigten Benutzer-ID übereinstimmt. Der Vergleich ignoriert äußere Leerzeichen und normalisiert Unicode nach NFC. Groß- und Kleinschreibung muss mit dem gespeicherten Namen übereinstimmen.

Die Lobby zeigt den Namen aus `charwali_profile` und das gespeicherte Guthaben aus `spielstaende.spielstand.token` jeweils zur Benutzer-ID an. Ein fehlender oder nicht lesbarer Guthabendatensatz wird gemeldet. Die Anmeldung enthält keinen Pfad zur Anlage oder Reparatur von Profilen und Guthaben. Es gibt keine SQL-Migration.

## Testergebnisse

Die Integrationstests liefen auf Loopback mit isoliertem PostgreSQL 17, GoTrue, PostgREST und Chromium. Für den Anmeldetest wurden alle 31 versionierten Migrationen auf das lokale Basisschema angewendet. Desktop- und mobile Chromium-Kontexte nutzten ausschließlich synthetische Konten.

| Prüfung | Ergebnis |
| --- | --- |
| Registrierung mit drei Feldern und vier getrennten Konten | Bestanden |
| Bestehendes synthetisches Konto „Nasir60“ | Richtiger Profilname und vorhandene 100 Test-Token sichtbar |
| Falsches oder leeres Passwort und Name eines anderen Kontos | Abgewiesen. Nach falschem Namen und Neuladen keine Sitzung |
| Kontowechsel, vier getrennte Sitzungen und zwei Tabs im selben Browserkontext | Richtige Benutzer-IDs, Spielernamen und Guthaben im jeweils geprüften Konto |
| Neuladen | Letzter Spielername wird als Hinweis und Eingabewert übernommen. Guthaben nach Neuladen weiterhin sichtbar. App speichert kein Passwort |
| Freiwilliges Profilfoto | Platzhalter ohne Foto. Foto hinzufügen und ändern möglich. Entferntes Foto nach Neuladen weiterhin entfernt |
| Datenbestand | Vollständige Guthabendatensätze der vier Testkonten vor und nach Anmeldung beziehungsweise Fototests identisch. Abgewiesene Anmeldung legt kein Konto an |
| Datenbankrechte | Separater SQL-Test zu RLS, RPCs und API-Rechten bestanden. Sechs Testkonten und vollständiger Bestand von 470 Token unverändert |
| Passwort-Wiederherstellung | Gültiger, verwendeter und abgelaufener Link geprüft. Neuanmeldung mit den drei Feldern zeigt die vorhandenen 137 Test-Token. Vollständige Konten-, Profil- und Guthabensnapshots blieben identisch |
| Administration mit simulierten API-Antworten | Anmeldung, Profilname und getrennte Administrator-Anzeigenamen bestanden |
| Produktionsbuild und Lint | Bestanden mit bestehenden Warnungen zu Bundle-Größe und Lint |
| Vollständiger Spieltest | Erreichte die Kartenverteilung. Bei der Sortierung erschien „7 Kreuz“ nach dem Ziehen im Test nicht im erwarteten Pack. Nach 30 Sekunden abgebrochen, Aufdecken und Abschluss damit offen |

## Offene Prüfungen

Das Online-Projekt Charwali-Neu (`usgmhzenfqiytukdoruu`) wurde für diese Arbeit nicht aufgerufen. Der gemeldete Fehler für das echte Konto Nasir60 und dessen bestehendes Guthaben ist deshalb online nicht nachgeprüft. Falls die neue Version einen Profil- oder Guthabenfehler meldet, sind die Lesbarkeit der Data API und die Zuordnung der gespeicherten Zeilen zur bestehenden Auth-ID zu prüfen. Aus den lokalen Ergebnissen lässt sich keine Aussage dazu ableiten, ob eine dieser Ursachen online vorliegt.

Die Ursache des Zeitlimits beim Sortieren ist offen. Der zusätzliche fokussierte Wiederholungslauf konnte wegen fehlenden Speicherplatzes beim Start der Docker-Testcontainer nicht ausgeführt werden. Eine gesonderte Ausführung aller Browser-Suiten zu Training, Gebühren und Offline-Fristen war nicht Teil dieses Tests. Ihre Anmeldeschritte wurden an das wiederhergestellte Pflichtfeld angepasst. Es gab keinen Online-Zugriff, keinen Merge und kein Deployment.
