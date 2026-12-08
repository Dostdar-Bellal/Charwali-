# Testbericht · Profilfoto, Spielername und Anmeldung

Stand 8. Dezember 2026. Aktiver Einstieg ist `src/main.jsx` mit `src/App_neu.jsx`. Getestet wurde mit isolierten Datenbanken und synthetischen Konten.

## Ursachen und Änderungen

- Die Lobby verwendete vor dem Laden des Profils Auth-Metadaten oder die E-Mail-Adresse als Anzeigenamen. Sie verwendet nun ausschließlich den gespeicherten Spielernamen des aktuellen Supabase-Profils. Bis er verfügbar ist, steht dort „Spieler“. Die serverseitige Namenseindeutigkeit und der Profilspeicher bleiben erhalten.
- Der vorhandene Profilfoto-RPC erlaubte bereits `null`, aber die Oberfläche bot keine Entfernung an. Die Lobby bietet jetzt Hinzufügen, Ändern und Entfernen an. Lobby und Spieltisch zeigen 👤 bei fehlenden oder nicht darstellbaren Fotos. Für den Tisch werden Fotos weiterhin nach Benutzer-ID zugeordnet. Ein Foto-Schreibzugriff verwendet den dafür geprüften Konto-Token. Eine ältere Profilabfrage kann eine bereits bestätigte Änderung nicht überschreiben.
- Supabase sendete Anmeldeereignisse über einen gemeinsamen BroadcastChannel an andere Tabs derselben Herkunft. Mit tabbezogenem Speicher konnte so die angezeigte Identität von der tatsächlich gespeicherten Sitzung abweichen. Die Sitzung bleibt im tabbezogenen `sessionStorage`, während der Auth-Kanal pro Dokument getrennt ist. Das bisherige Speicherformat bleibt erhalten. Der reguläre Client übernimmt keine impliziten Sitzungs-Token aus URL-Fragmenten mehr. Er tauscht Autorisierungscodes über PKCE mit dem Verifier des anfordernden Tabs aus. Ein Kontowechsel startet den kontobezogenen UI-Zustand neu. Die Abmeldung gilt lokal. Passwort-Anforderung und Passwortwechsel verwenden weiterhin einen separaten Wiederherstellungsclient.
- Bereits bestätigte Registrierungen können sich weiterhin mit E-Mail-Adresse und Passwort anmelden. Wird ein E-Mail-Bestätigungslink in einem anderen Tab oder Browser geöffnet, steht dort der PKCE-Verifier für die automatische Anmeldung nicht zur Verfügung.

## Prüfungen

| Prüfung | Beobachtung |
| --- | --- |
| Vier getrennte Chromium-Kontexte mit GoTrue, PostgREST und PostgreSQL 17 | Registrierung und Anmeldung ohne Foto, eine erneute Anmeldung mit Foto und vier verschiedene Auth-IDs gleichzeitig bestätigt. Zwei Kontexte verwendeten Mobilgeräte-Emulation. |
| Profilfoto | Platzhalter, Upload, Neuladen, Austausch, Entfernung und gespeichertes SQL-`NULL` geprüft. Zwei unterschiedliche Fotos blieben auf dem Spieltisch den jeweiligen Konten zugeordnet, auch bei unterschiedlicher Sitzansicht. |
| Identität und Name | Alle Anzeigenamen entsprachen dem jeweiligen Supabase-Profil. Der Anmeldename wurde ohne E-Mail angezeigt. Zwei Tabs desselben Browserkontexts behielten ihre unterschiedlichen Konten beim An- und Abmelden. Ein Testlink mit den impliziten Token eines anderen synthetischen Kontos ersetzte die Sitzung nicht. |
| Tischbeitritt und Spielstart | Vier Spieler traten demselben Tisch bei, auch ohne Profilfoto. Kartengeberwahl und Ausgabe der vier Kartenhände bestanden. |
| Vollständiger Spielablauf | Der ergänzte Browserlauf sortierte und bestätigte die vier Hände innerhalb der gemeinsamen Frist. Danach wurden 16 Aufdeckaktionen in vier Runden, die jeweilige Gewinneranzeige in allen vier Sitzungen und die abschließende Phase `auswertung` geprüft. |
| Guthaben | Sämtliche Spalten aller vier Guthabenzeilen wurden vor und nach den Profilfoto- und Anmeldeaktionen verglichen. Der Bestand war identisch. |
| API-Rechte | Die erweiterte SQL-Suite auf PostgreSQL 17 bestätigte, dass ein Konto das Foto eines anderen Kontos weder überschreibt noch entfernt. Namens- und Profilrechte sowie der vollständige Testbestand mit sechs Konten und 470 Token bestanden. |
| Passwort-Wiederherstellung | Lokaler Browsertest mit GoTrue und Mailpit bestanden. Gültige, verbrauchte, abgelaufene und fehlende Links sowie identische Antworten für bekannte und unbekannte Adressen geprüft. Konten, Profile und vollständige Guthaben blieben erhalten. |
| Produktionsbuild und Lint | Vite-Build erfolgreich. Die bestehende Bundle-Größenwarnung wurde ausgegeben. Oxlint beendete sich erfolgreich mit vorhandenen Warnungen. |

Der gezielte Browserlauf ist `node tests/spielerprofil/vier-browser.mjs --profilfoto` in der isolierten Testumgebung. Die SQL-Kontrollen stehen in `tests/api-rechte/nachher.sql`. Ein früherer Lauf endete beim Ablegen einer Karte mit einem Timeout. Im erneuten vollständigen Lauf sortierten die vier Browsertests parallel innerhalb der gemeinsamen Serverfrist und prüften jede Karte im Zielpack. Die Zeitlimits der App und die Spielregeln wurden dafür nicht geändert. Die Tests verwendeten die vorhandenen Migrationen unverändert. Die echte Online-Datenbank sowie reale Spielergeräte wurden nicht verwendet. Es gab keine Änderungen an Online-Konten oder Guthaben, kein Deployment und keinen Merge.

## Erneute Anmeldung nach dem Abmelden

Die Anmeldung zeigt standardmäßig E-Mail und Passwort. Das Feld „Spielername“ und die Zustimmung zu den Nutzungsbedingungen gehören zum separat geöffneten Registrierungsformular. Das Anmeldeformular kennzeichnet die Felder für die automatische Ausfüllung durch den Browser. Ein leeres Passwort blockiert die Anmeldung. Der Browserlauf prüfte diese Sperre nach dem Abmelden und danach die erfolgreiche Anmeldung mit Passwort.

## Letzten Spielernamen merken

Das Anmeldefenster zeigt den zuletzt aus dem Supabase-Profil geladenen Spielernamen nach dem Abmelden und Neuladen als Hinweis an. Gespeichert werden lokal nur dieser Name und der Zeitstempel der erfolgreichen Anmeldung. Die Anmeldung verwendet weiter E-Mail und Passwort. Das Passwortfeld bleibt nach dem Neuladen ohne Browser-Autofill leer.

Der isolierte Browserlauf prüfte den Hinweis vor und nach dem Neuladen, einen Kontowechsel im selben Tab, den anschließend aktualisierten Hinweis und ein nach dem Neuladen weiterhin entferntes Foto. Er verglich die vollständigen Testguthaben vor und nach den Profil- und Anmeldeaktionen. Der Lauf und der Produktionsbuild waren erfolgreich.
