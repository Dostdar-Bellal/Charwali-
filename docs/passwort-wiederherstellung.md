# CHARWALI · Passwort-Wiederherstellung

Die Wiederherstellung setzt ein existierendes Supabase-Auth-Konto voraus. Die Anmeldung zeigt „Passwort vergessen?“. Supabase versendet für das jeweilige Konto die Wiederherstellungsmail. Die Oberfläche antwortet unabhängig vom Konto mit demselben Hinweis. Eine erfolgreiche Änderung betrifft das Auth-Passwort. Spieler-ID, Profil und Guthaben werden über diesen Ablauf nicht geschrieben.

## Supabase und SMTP für die Online-Freigabe

1. **Authentication → Providers → Email.** E-Mail-Anmeldung verwenden. Für die spätere Veröffentlichung die E-Mail-Bestätigung gemäß dem Freigabeplan testen. Die Mindestlänge auf mindestens 12 Zeichen setzen und weitere Passwortregeln auf dem Zielprojekt prüfen. Die Oberfläche prüft 12 Zeichen, Passwortbestätigung und höchstens 72 UTF-8-Bytes. GoTrue prüft die serverseitige Passwortregel zusätzlich.
2. **Authentication → URL Configuration.** Als **Site URL** die kanonische HTTPS-Adresse des CHARWALI-Frontends setzen. Dort die exakte Wiederherstellungsadresse mit Query-Parameter als Redirect URL zulassen, beispielsweise `https://<charwali-domain>/?passwort=neu`. Für eine geschützte Vorschau nur deren konkrete HTTPS-Adresse im zugehörigen Testprojekt hinzufügen. Bei der lokalen Prüfung beispielsweise `http://127.0.0.1:4221/?passwort=neu` zulassen. Der Vercel-Root liefert die Seite, daher ist kein eigener Rewrite für den Ablauf erforderlich.
3. **Authentication → Email Templates → Reset Password.** Den Betreff `CHARWALI · Passwort zurücksetzen` setzen und den Inhalt aus [passwort-wiederherstellung.html](../supabase/templates/passwort-wiederherstellung.html) übernehmen. Entscheidend ist der Link `{{ .RedirectTo }}#token_hash={{ .TokenHash }}`. Der Fragmentwert bleibt beim normalen Seitenaufruf aus der HTTP-URL. Die App entfernt ihn aus der Adresszeile und verifiziert ihn erst beim Speichern mit `type: 'recovery'`. Die Standardvorlage mit `ConfirmationURL` passt zu diesem Ablauf nicht. Andere Auth-E-Mail-Vorlagen bleiben unverändert.
4. **Authentication → SMTP Settings.** Einen SMTP-Dienst mit verifizierter Absenderdomain konfigurieren. Absenderadresse und Anzeigename, SMTP-Host, TLS-Port und Anmeldedaten entsprechend dem Anbieter hinterlegen. SPF und DKIM einrichten und DMARC gemäß der Absenderdomain prüfen. SMTP-Zugangsdaten ausschließlich serverseitig hinterlegen. Das Frontend benötigt nur die Supabase-URL und den Publishable Key.
5. **Fristen, Limits und Zustellung testen.** Die Gültigkeitsdauer für E-Mail-OTP beziehungsweise Recovery-Links prüfen. Der lokale Test verwendet eine explizite GoTrue-Einstellung von 3.600 Sekunden. Das Intervall zwischen Mails und die serverseitige Versandbegrenzung auf dem Zielprojekt prüfen. Link- und Klicktracking für diese Nachrichten deaktivieren, damit die URL samt Fragment unverändert bleibt. In mindestens zwei echten Postfächern prüfen, dass Links in den erlaubten Host führen, im Spamfilter funktionieren und nach Verwendung oder Ablauf abgewiesen werden. Auch die neutrale Antwort für eine unbekannte Adresse in der Zielkonfiguration prüfen.

Bei lokalen Supabase-CLI-Projekten kann die Vorlage in `supabase/config.toml` eingebunden werden. Pfade beziehen sich auf das Projektverzeichnis.

```toml
[auth.email.template.recovery]
subject = "CHARWALI · Passwort zurücksetzen"
content_path = "./supabase/templates/passwort-wiederherstellung.html"
```

Der Eintrag gehört in die jeweilige lokale Projektkonfiguration. Weder diese Anleitung noch der Release-Branch konfigurieren automatisch die gehostete Supabase-Instanz.

- [Supabase Auth Redirect URLs](https://supabase.com/docs/guides/auth/redirect-urls)
- [Supabase E-Mail-Vorlagen](https://supabase.com/docs/guides/auth/auth-email-templates)
- [Supabase Custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp)
