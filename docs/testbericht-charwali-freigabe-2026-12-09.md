# CHARWALI · Offene Freigabeprüfungen vom 9. Dezember 2026

Ausgangspunkt ist `01fe36c` auf `codex/charwali-tischfreigabe`. Die bereits bestandenen Prüfungen zu Build, Lint, Migrationsprüfsummen und Darstellung wurden übernommen.

## Isolierte technische Abnahme

Für die ausstehenden Spieltests wurden PostgreSQL 17.12, Supabase Auth (GoTrue 2.184.0) und PostgREST 12.2.12 mit neuen lokalen Testdaten eingesetzt. Alle 31 Migrationen liefen in der isolierten Testdatenbank. Die Anwendung und alle Testdienste waren ausschließlich über Loopback erreichbar. Der Test verwendet die bereits vorhandene Sortieroption zum Antippen der Karten. Der Vierling-Test legt das Vierling-Pack und danach die neun Restkarten ab, wie es die unveränderte Oberfläche vorsieht.

Alle fünf Einsatzstufen bestanden mit je vier angemeldeten Spielern pro Tisch, Kartenverteilung, Sortierung, vier Aufdeckrunden, angezeigten Rundengewinnern und Prüfung der Guthaben. Die Tische 1 und 2 sowie 3 und 4 liefen jeweils parallel. Die Tests verglichen pro abgeschlossener Runde die Summe der Testguthaben, den verbleibenden Topf und die gebuchten Gebühren mit den Sollwerten.

| Einsatz pro Spieler | Topf | Gebühr | Auszahlung insgesamt |
| ---: | ---: | ---: | ---: |
| 5 | 20 | 1 | 19 |
| 10 | 40 | 2 | 38 |
| 20 | 80 | 4 | 76 |
| 50 | 200 | 10 | 190 |
| 100 | 400 | 20 | 380 |

Der zusätzliche Lauf an Tisch 3 bestand. Er prüfte den Abschluss der regulären Hand, gesperrtes Weiterspielen bei zu wenig Guthaben, Rückkehr zur Lobby, Spielerwechsel, Vierling und anschließendes Weiterspielen nach Zustimmung aller vier Spieler. Die nächste Hand startete mit 80 Token im Topf. Die fünf zusätzlichen Markierungsfelder der isolierten Testguthaben blieben erhalten. Ein früherer Lauf konnte diese Prüfung nicht abschließen, weil der Test seine Guthabenmarkierung zu früh setzte. Der geprüfte Ablauf markiert jetzt nach Anlage des Testprofils und kontrolliert den Eintrag vor dem Spiel.

Die wirksamen Tabellenrechte der Rollen `anon` und `authenticated` wurden lokal für Profile, Guthaben und private Karten geprüft. RLS war für alle drei Tabellen aktiv. Keine der beiden Rollen hatte direkte INSERT-, UPDATE-, DELETE-, TRUNCATE-, REFERENCES- oder TRIGGER-Rechte auf diesen Tabellen. Gehostetes Realtime und produktive Cron-Jobs waren nicht Teil des Loopback-Tests.

## Produktion und Vercel

Die bestehende Adresse `https://charwali.vercel.app` lieferte HTTP 200. Der ausgelieferte Build verweist auf `usgmhzenfqiytukdoruu`. Supabase Auth akzeptierte den darin veröffentlichten Publishable Key bei der Health-Abfrage. Anonyme REST-Leseanfragen mit diesem Schlüssel und `limit=0` für Profile, Guthaben und private Karten lieferte die API mit HTTP 401 und SQLSTATE 42501 zurück. Es wurden weder Spielerdatensätze angefordert noch Produktionsschlüssel in der Ausgabe protokolliert. Der Lauf bestätigt den aktuell ausgelieferten Build. Die im Dashboard für zukünftige Builds gespeicherten Werte und der vollständige produktive Rollen- und Realtime-Stand sind dadurch nicht verifiziert.

1. Im [Vercel-Dashboard](https://vercel.com/charwali/charwali/settings/environment-variables) beide vorhandenen Variablen öffnen und unter **Production** nachsehen. `VITE_SUPABASE_URL` muss `https://usgmhzenfqiytukdoruu.supabase.co` sein. `VITE_SUPABASE_PUBLISHABLE_KEY` muss exakt dem aktiven **Publishable key** desselben [Supabase-Projekts](https://supabase.com/dashboard/project/usgmhzenfqiytukdoruu/settings/api-keys) entsprechen. Die Werte im Dashboard vergleichen.
2. Unter **Preview** dürfen Spieltests nur gegen ein separates Testprojekt laufen. Die beiden Werte müssen aus demselben Testprojekt stammen. Falls beide Preview-Werte auf Charwali-Neu zeigen, ist diese Preview für einen buchenden Spieltest ungeeignet.
3. Vor dem Merge die Betreiberwerte unter **Production** bestätigen. Die fünf Variablen stehen in [Rechtstexte und Veröffentlichungskonfiguration](rechtstexte-veroeffentlichung.md). Nach Freigabe den Vercel-Build zu `main` und die Zuordnung zur Domain prüfen. Die drei Rechtsseiten in beiden Sprachen kontrollieren. Die Produktivabnahme mit einem bestehenden Konto auf Anmeldung, eigene Guthabenanzeige und lesenden Lobbyabruf beschränken.

## Prüfung der Entwürfe

- **Impressum.** Die bestätigten Betreiberwerte müssen auf DE und EN tatsächlich angezeigt werden. Prüfen, ob ein weiterer unmittelbarer Kontaktweg, Register- oder Steueridentifikationsnummern, eine verantwortliche Person nach MStV, Aufsichtsangaben oder Verbraucherstreitbeilegung für diesen Betreiber einschlägig sind. Die Abschnitte mit offenen Prüfpunkten gehören nach Klärung aus dem veröffentlichten Text entfernt. [§ 5 DDG](https://www.gesetze-im-internet.de/ddg/__5.html)
- **Datenschutz.** Zwecke, Rechtsgrundlagen und berechtigte Interessen abschließend festlegen. Tatsächliche Anbieter, Vertragsparteien, Regionen, Unterauftragsverarbeitung, SMTP, Protokolle, Übermittlungen, Garantien und Auskunftsmöglichkeit dazu bestätigen. Fristen für Konten, Spiele, Gebührenprotokolle, Logs und Backups sowie den Löschprozess konkretisieren. Chat- und Moderationsfristen mit den tatsächlich laufenden Jobs abgleichen. Der Entwurf nennt den seitdem hinzugekommenen lokal gespeicherten Spielernamen und Anmeldezeitpunkt noch nicht. Diesen Browserzugriff zusätzlich aufnehmen und zusammen mit dem übrigen Browserspeicher und etwaigen Vercel-Diensten nach TDDDG bewerten. Prüfen, ob Angaben zu Datenschutzbeauftragten, Pflichtfeldern und Folgen der Nichtbereitstellung oder automatisierten Entscheidungen einschlägig sind. [Art. 13 DSGVO](https://eur-lex.europa.eu/eli/reg/2016/679/oj) · [§ 25 TDDDG](https://www.gesetze-im-internet.de/ttdsg/__25.html)
- **Nutzungsbedingungen.** Registrierung, Start-Token, Gebühren, Moderation und Abbruchregeln stehen im Entwurf. Teilnahmealter, Vertragsschluss und Beendigung, Folgen einer Sperre oder Kontolöschung für virtuelle Token, Einspruch, Haftung, Verfügbarkeit und Bedingungen für spätere Änderungen rechtlich prüfen. Die tatsächliche Registrierungsfreigabe muss zu beiden Sprachfassungen passen. Entscheiden, ob und wie Zustimmung und Textversion verbindlich nachgewiesen und bestehende Spieler über die freigegebene Fassung informiert werden. Beide Sprachen gemeinsam freigeben und danach Entwurfskennzeichnung und Versionswert aktualisieren.

Eine verbindliche rechtliche Freigabe liegt laut Betreiber noch nicht vor. Die öffentliche Freischaltung der geprüften Branch-Version bleibt bis zur Freigabe und zur bestätigten Produktionskonfiguration offen.

Es gab keine Änderungen am Anwendungscode, an Spielregeln, an der Produktionsdatenbank oder an Vercel. Es wurde weder nach `main` gemergt noch ein Produktionsdeployment ausgelöst.
