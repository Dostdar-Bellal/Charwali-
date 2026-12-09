# CHARWALI · Rechtstexte und Veröffentlichungskonfiguration

Die Rechtstexte sind **Entwürfe bis zur rechtlichen Freigabe**. Betreiberwerte werden bei der späteren Veröffentlichung über Vercel konfiguriert. In Git werden ausschließlich die Bezeichnungen der Variablen und fiktive Testwerte geführt.

## Betreiberangaben bereitstellen

In Vercel unter **Project Settings → Environment Variables** die bestätigten Werte für das vorgesehene Release-Environment setzen. Die Variablen müssen beim Vite-Build verfügbar sein.

| Variable | Eintrag |
| --- | --- |
| `VITE_CHARWALI_BETREIBER_NAME` | Vollständiger bestätigter Name |
| `VITE_CHARWALI_BETREIBER_STRASSE` | Straße und Hausnummer |
| `VITE_CHARWALI_BETREIBER_ORT` | Postleitzahl und Ort |
| `VITE_CHARWALI_BETREIBER_LAND` | Land |
| `VITE_CHARWALI_BETREIBER_EMAIL` | Bestätigte Kontaktadresse ohne `mailto:` |

Die Werte werden bei einem absichtlich damit erzeugten Build im Browser öffentlich sichtbar, wie für das Impressum vorgesehen. Die Werte daher ausschließlich in der freigegebenen Deployment-Konfiguration setzen. Für Tests fiktive Werte oder einen Build ohne Betreiberangaben verwenden. Eine lokale `.env.local` ist durch `.gitignore` ausgenommen. Für die spätere Veröffentlichung die Werte im fertigen Build kontrollieren.

Die direkten Links lauten `/?recht=impressum&lang=de`, `/?recht=datenschutz&lang=de` und `/?recht=nutzungsbedingungen&lang=de`. Für Englisch `lang=en` verwenden. Beide Sprachfassungen zeigen den Entwurfsstatus.

## Supabase-Konfiguration für den nächsten Build

Der Betreiber hat am 9. Dezember 2026 bestätigt, dass die Production-URL auf Charwali-Neu verweist und der aktive Publishable Key dieses Projekts in Vercel geschützt unter `VITE_SUPABASE_PUBLISHABLE_KEY` ausschließlich für **Production** gespeichert wurde. Es gab weder eine Schlüsselrotation noch ein neues Deployment. Beim nächsten ausdrücklich freigegebenen Produktionsbuild das richtige Projekt und die Annahme des Publishable Keys mit einer Health-Abfrage und lesenden API-Prüfungen bestätigen.

**Preview** hat noch kein separates Testprojekt. Für buchende Tests braucht die Preview später URL und Publishable Key desselben isolierten Testprojekts. Der Programmcode erwartet einen Publishable Key. Ein Supabase Secret Key oder `service_role`-Schlüssel gehört niemals in eine im Browser ausgelieferte `VITE_*`-Variable. [Supabase-Schlüsseltypen](https://supabase.com/docs/guides/api/api-keys)

## Rückfragen an den Betreiber

Name, ladungsfähige Anschrift und E-Mail liegen bereits vor. Ihre Werte bleiben außerhalb von Git.

1. **Impressum.** Wer betreibt CHARWALI rechtlich, die bereits benannte natürliche Person oder ein Unternehmen beziehungsweise Verein? Gibt es einen Geschäfts- oder Vereinsnamen, einen zweiten direkten Kontaktweg, Register und Registernummer oder eine USt-IdNr. beziehungsweise Wirtschafts-IdNr.? Soweit einschlägig, bitte Vertretung, zuständige Aufsicht und Angaben zur Verbraucherstreitbeilegung nennen. Eine persönliche Steuernummer gehört nicht ins Impressum.
2. **Dienstleister.** Bitte die Vertragspartner und tatsächlichen Regionen für Supabase und Vercel, den Anbieter für Auth-E-Mails und den Status der Auftragsverarbeitungsverträge angeben. Sind Vercel Analytics, Speed Insights oder weitere Dienste aktiv? Angaben zu Unterauftragnehmern, Zugriffsländern und Übermittlungsgarantien aus den Vertragsunterlagen übernehmen. Falls es eine datenschutzbeauftragte Person gibt, bitte deren vorgesehenen Kontakt nennen.
3. **Speicherfristen und Löschung.** Wer bearbeitet Löschanfragen, wie wird die Identität geprüft und wann werden Konten, Profile, Spiel- und Gebührenprotokolle, technische Logs sowie Sicherungen gelöscht oder anonymisiert? Welche Frist gilt je Kategorie, oder anhand welcher Kriterien wird sie bestimmt? Wie werden Löschungen nach einer Wiederherstellung berücksichtigt?
4. **Teilnahme und Nutzungsbedingungen.** Ist die Registrierung zum Start öffentlich oder auf bestehende Konten beschränkt? Welche Alters- und Ländervoraussetzungen gelten? Wie werden Kontokündigung, Sperre und Einspruch behandelt, und wie soll mit virtuellen Token nach Kontoschließung umgegangen werden? Wer prüft die Texte und bestätigt die gemeinsame Freigabe der deutschen und englischen Fassungen?
5. **Lokaler Namenshinweis.** Soll der Browser den letzten bestätigten Spielernamen bis zur nächsten erfolgreichen Anmeldung beziehungsweise zum manuellen Löschen behalten oder soll eine kürzere Frist gelten? Die zulässige Ausgestaltung und eine mögliche Einwilligung nach § 25 TDDDG sind vor Freigabe zu prüfen.

## Offene Freigabepunkte

| Thema | Vor Veröffentlichung zu bestätigen |
| --- | --- |
| Anbieterkennzeichnung | Name, ladungsfähige Anschrift und E-Mail mit der bestätigten Vorlage abgleichen. Prüfen, ob ein weiterer unmittelbarer Kontaktweg, Register- oder Steueridentifikationsnummern, eine verantwortliche Person nach MStV, Aufsicht oder berufsrechtliche Angaben und Verbraucherstreitbeilegung einschlägig sind. Unbestätigte Angaben ergänzen, sobald ihre Anwendbarkeit geklärt ist. |
| Datenschutz und Auftragsverarbeitung | Vertragspartner, konkrete Empfänger, Regionen, Protokolle und deren Fristen für Supabase und Vercel bestätigen. SMTP-Anbieter und dessen Datenverarbeitung ergänzen. Auftragsverarbeitungsverträge, Unterauftragnehmer und deren Rollen prüfen. |
| Rechtsgrundlagen und internationale Übermittlung | Rechtsgrundlagen je Zweck und ggf. Interessenabwägung dokumentieren. Datenflüsse, Zugriffsländer, Angemessenheitsgrundlagen oder Garantien und Wege zum Erhalt einer Kopie der Garantien konkretisieren. Datenschutzbeauftragte und weitere Pflichtangaben nach Art. 13 DSGVO prüfen, soweit einschlägig. |
| Browserspeicher | Finale Umgebung einschließlich optionaler Vercel-Dienste inventarisieren. Notwendigkeit und Einwilligung für den Zugriff auf Endgeräte nach § 25 TDDDG prüfen, insbesondere für den zuletzt bestätigten Spielernamen mit Anmeldezeitpunkt und die optionalen Einstellungen. Die Speicherdauer des Namenshinweises festlegen und mit der tatsächlichen Implementierung abgleichen. Externe YouTube-Links und ihre Auswirkungen im Release-Build abnehmen. |
| Kontolöschung und Sicherungen | Zuständigkeit, Identitätsprüfung, Fristen und Löschung oder Anonymisierung für Konto, Profile, Spiel- und Gebührenprotokolle festlegen. Sicherungsfristen und den Umgang mit bereits gelöschten Daten nach einer Wiederherstellung bestätigen. Für Chat und Moderation die bereits implementierten Fristen und den Umgang mit offenen Fällen übernehmen. |
| Spielbedingungen | Deutsche und englische Texte gemeinsam freigeben. Alters- und Teilnahmevoraussetzungen, Zeitpunkt des Vertragsschlusses, Kontobeendigung, Folgen einer Sperre oder Löschung für Token, Haftung, Verfügbarkeit, Moderations- und Einspruchsverfahren sowie Änderungen prüfen. Prüfen, ob die Regeln für digitale Produkte auf das konkrete kostenlose Angebot anwendbar sind. Für den Start die tatsächliche Registrierungsfreigabe bestätigen. Den Entwurfsstatus und Versionswert erst nach Freigabe ändern. |
| Bestätigung | Die Registrierung über die App erfordert ein aktives Häkchen und sendet die Entwurfsfassung als `nutzungsbedingungen_version` in den Auth-Benutzermetadaten. Das Feld ist benutzeränderbar und die UI kann durch direkte Auth-API-Aufrufe umgangen werden. Vor Veröffentlichung prüfen, ob eine zusätzlich serverseitig verbindliche und nachweisbare Bestätigung erforderlich ist. Bestehende Konten erhalten durch die Änderung keine rückwirkende Bestätigung. |
| Sprachfassungen | In beiden Texten Angaben zum Anbieter, zu Empfängern, Fristen, Rechten und Spielbedingungen abschließend abgleichen. Platzhalter und interne Prüfhinweise nach Klärung entfernen. Die freigegebenen Fassungen samt Datum festhalten. |
| Kommerzielle Angebote | Dieser Frontend-Build lädt weder bezahlte Lobby-Anzeigen noch deren Verwaltung. Die Werbebelohnungen bleiben gesperrt. Es gibt keinen Kaufpfad für Token. Vor der Freigabe zusätzlich prüfen, dass in der Zielumgebung keine bezahlten Kampagnen eingeplant oder Werbe- und Zahlungsanbieter aktiviert sind. |

## Grundlagen

- [§ 5 DDG](https://www.gesetze-im-internet.de/ddg/__5.html)
- [DSGVO, insbesondere Art. 6, 13, 15–22 und 44 ff.](https://eur-lex.europa.eu/eli/reg/2016/679/oj)
- [§ 25 TDDDG](https://www.gesetze-im-internet.de/ttdsg/__25.html)
- [§ 36 VSBG](https://www.gesetze-im-internet.de/vsbg/__36.html)
- [Löschprozess für Tischkommunikation und Moderation](testbericht-charwali-kommunikation-loeschfristen.md)
- [Passwort-Wiederherstellung und SMTP](passwort-wiederherstellung.md)
