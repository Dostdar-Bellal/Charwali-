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

## Bestätigte Betreiberentscheidungen

- Kostenloser Betrieb als Privatperson ohne Gewinnerzielungsabsicht. Kontakt per E-Mail. Die private Telefonnummer bleibt vorbehaltlich der Prüfung der gesetzlichen Anforderungen unveröffentlicht.
- Öffentliche kostenlose Registrierung weltweit, soweit gesetzlich zulässig, ab 18 Jahren. Neue Konten erhalten einmalig 100 Start-Token. Token haben keinen Geldwert und sind weder käuflich noch auszahlbar.
- Freiwillige Deaktivierung mit 30 Tagen Wiederherstellungsfrist. Gesetzliche Löschansprüche bleiben unberührt. Inaktive Konten und Guthaben bleiben erhalten, soweit die Aufbewahrung zulässig ist.
- Verwarnung, vorübergehende oder dauerhafte Sperre je nach Schwere des Verstoßes. Einspruch per E-Mail. Guthaben bleiben während einer Sperre erhalten. Datenschutzanfragen, Löschanfragen und Beschwerden bearbeitet der Betreiber persönlich.
- Der lokale Namenshinweis bleibt bis zur nächsten erfolgreichen Anmeldung mit einem anderen Namen oder zum manuellen Löschen im Browser gespeichert. Die zulässige Ausgestaltung bleibt Teil der Datenschutzprüfung.
- Bezahlte Lobby-Werbeflächen und freiwillige Werbevideos mit Token-Belohnung bleiben zum Start deaktiviert. Die Funktionen bleiben für später technisch erhalten. Während einer laufenden Partie ist keine störende Werbung vorgesehen.
- Der Betreiber prüft die endgültigen deutschen und englischen Fassungen selbst und gibt sie ausdrücklich frei.

## Noch zu klären

1. **Impressum.** Als Betreiber prüfen, ob E-Mail als vorgesehener Kontakt genügt, ob ein weiterer direkter Kontaktweg nötig ist und welche sonstigen Anbieterpflichten auf den konkreten Betrieb zutreffen.
2. **Dienstleister und Datenflüsse.** Vertragspartner, Regionen, Auth-Mailanbieter, Auftragsverarbeitungsverträge, Unterauftragnehmer und Übermittlungsgarantien anhand der tatsächlichen Konfiguration bestätigen. Der Status von Vercel Analytics und Speed Insights wurde noch nicht vollständig mitgeteilt.
3. **Aufbewahrung und Löschung.** Fristen oder Kriterien für Konten, Profile, Spiel- und Gebührenprotokolle, technische Logs und Sicherungen festlegen. Festlegen, wann die 30 Tage beginnen, wie Wiederherstellung und Identitätsprüfung ablaufen, was nach Ablauf mit Konto und Token geschieht und wie gesetzliche Löschansprüche vorrangig bearbeitet werden.
4. **Technische Abnahme.** Vor Veröffentlichung nachweisen, wie öffentliche Registrierung, Altersvoraussetzung, Deaktivierung, Wiederherstellung, Sperre und Einspruch organisatorisch und technisch umgesetzt werden. Die Entwurfstexte allein ändern weder die Auth-Einstellungen noch den Spielbetrieb.
5. **Freigabe durch den Betreiber.** Beide Fassungen einschließlich des lokalen Namenshinweises, der Datenaufbewahrung und des Moderationsverfahrens gemeinsam prüfen und die freigegebenen Fassungen festhalten.

## Offene Freigabepunkte

| Thema | Vor Veröffentlichung zu bestätigen |
| --- | --- |
| Anbieterkennzeichnung | Name, ladungsfähige Anschrift und E-Mail mit der bestätigten Vorlage abgleichen. Prüfen, ob ein weiterer unmittelbarer Kontaktweg, Register- oder Steueridentifikationsnummern, eine verantwortliche Person nach MStV, Aufsicht oder berufsrechtliche Angaben und Verbraucherstreitbeilegung einschlägig sind. Unbestätigte Angaben ergänzen, sobald ihre Anwendbarkeit geklärt ist. |
| Datenschutz und Auftragsverarbeitung | Vertragspartner, konkrete Empfänger, Regionen, Protokolle und deren Fristen für Supabase und Vercel bestätigen. SMTP-Anbieter und dessen Datenverarbeitung ergänzen. Auftragsverarbeitungsverträge, Unterauftragnehmer und deren Rollen prüfen. |
| Rechtsgrundlagen und internationale Übermittlung | Rechtsgrundlagen je Zweck und ggf. Interessenabwägung dokumentieren. Datenflüsse, Zugriffsländer, Angemessenheitsgrundlagen oder Garantien und Wege zum Erhalt einer Kopie der Garantien konkretisieren. Datenschutzbeauftragte und weitere Pflichtangaben nach Art. 13 DSGVO prüfen, soweit einschlägig. |
| Browserspeicher | Finale Umgebung einschließlich optionaler Vercel-Dienste inventarisieren. Notwendigkeit und Einwilligung für den Zugriff auf Endgeräte nach § 25 TDDDG prüfen, insbesondere für den zuletzt bestätigten Spielernamen mit Anmeldezeitpunkt und die optionalen Einstellungen. Die Speicherdauer des Namenshinweises festlegen und mit der tatsächlichen Implementierung abgleichen. Externe YouTube-Links und ihre Auswirkungen im Release-Build abnehmen. |
| Kontolöschung und Sicherungen | Zuständigkeit, Identitätsprüfung, Fristen und Löschung oder Anonymisierung für Konto, Profile, Spiel- und Gebührenprotokolle festlegen. Sicherungsfristen und den Umgang mit bereits gelöschten Daten nach einer Wiederherstellung bestätigen. Für Chat und Moderation die bereits implementierten Fristen und den Umgang mit offenen Fällen übernehmen. |
| Spielbedingungen | Deutsche und englische Texte gemeinsam freigeben. Alters- und Teilnahmevoraussetzungen, Zeitpunkt des Vertragsschlusses, Kontobeendigung, Folgen einer Sperre oder Löschung für Token, Haftung, Verfügbarkeit, Moderations- und Einspruchsverfahren sowie Änderungen prüfen. Prüfen, ob die Regeln für digitale Produkte auf das konkrete kostenlose Angebot anwendbar sind. Vor dem Start die Umsetzung der bestätigten öffentlichen Registrierung und des Mindestalters nachweisen. Den Entwurfsstatus und Versionswert erst nach Freigabe ändern. |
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
