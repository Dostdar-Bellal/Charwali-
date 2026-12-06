# CHARWALI · Testbericht zur Passwort-Wiederherstellung

**Zweig** `codex/charwali-tischfreigabe` · **Ausgangscommit** `33d1227`

| Prüfung | Beobachtung |
| --- | --- |
| Bekannte und unbekannte Adresse | Beide erhielten dieselbe neutrale Anzeige und dieselbe Auth-API-Antwort. Die Testmail wurde nur an das registrierte Konto gesendet. |
| Gültiger Link | Die echte SMTP-Testmail enthielt den Link. Das bloße Öffnen auf dem Tablet löste keinen Verifizierungsaufruf aus. In einem neuen Browserkontext wurde der Link beim Speichern serverseitig geprüft. Zu kurze und nicht übereinstimmende Passwörter wurden auf Deutsch zurückgewiesen. |
| Nach erfolgreicher Änderung | Das alte Passwort wurde abgewiesen, das neue erlaubte die Anmeldung mit derselben Spieler-ID. Die Wiederherstellung erzeugte keine dauerhafte Anmeldung für das Spiel. |
| Abgelaufener und bereits verwendeter Link | GoTrue wies beide beim Verifizieren zurück, die Oberfläche zeigte den deutschen Hinweis zur erneuten Anforderung. Der Ablauf wurde durch eine künstlich gealterte Versandzeit im Testkonto herbeigeführt. Auch eine bereits aktive Spielanmeldung erlaubte keinen Reset mit dem abgelaufenen Link. Ein Aufruf ohne Token wurde ebenfalls abgewiesen. |
| Bestandsschutz | Die vollständigen Zeilen der Profile und Guthaben sowie die Liste der Konto-IDs blieben identisch. Das Testprofil behielt Spielername, Profilfoto, Land und 137 Token. Die Gebührenanzahl blieb unverändert. |
| Regressionen | Produktionsbuild und Chromium-Veröffentlichungstests für Lobby, Spielansicht und PWA bestanden. Oxlint meldete die bestehenden 69 Warnungen und keine Fehler. |
| Darstellung | Chromium bei 320, 810 und 1440 CSS-Pixeln mit geprüftem Seitenlayout. |

## Testumgebung und Wiederholung

Chromium mit lokalem Vite-Produktionsbuild, GoTrue 2.184.0, PostgREST 12.2.12, PostgreSQL 16 sowie Mailpit 1.27.8 als SMTP-Testpostfach. Der Wiederherstellungs- und Loginpfad lief gegen den echten lokalen Auth-Dienst. Die Browser-Geräteprofile ersetzen keine Abnahme auf physischen Geräten.

Für die Wiederholung einen isolierten lokalen Stack mit dem CHARWALI-Basisschema, allen Migrationen und der konfigurierten [Recovery-Vorlage](passwort-wiederherstellung.md) vorbereiten. Die Tests schreiben ausschließlich synthetische Testkonten. `CHARWALI_TEST_SERVICE_KEY` ist der Dienstschlüssel dieses lokalen Teststacks.

```sh
export CHARWALI_TEST_APP=http://127.0.0.1:4221
export CHARWALI_TEST_API=http://127.0.0.1:54359
export CHARWALI_TEST_MAILPIT=http://127.0.0.1:8026
export CHARWALI_TEST_DB_CONTAINER=charwali-recovery-test-db
export CHARWALI_TEST_DB_PORT=55446
node tests/passwort-wiederherstellung/browser.mjs
```

Die Änderung benötigt keine neue Datenbankmigration. Die gehostete Supabase-Konfiguration und Online-Zustellung wurden nicht verwendet. Es gab keinen Merge und kein Deployment.
