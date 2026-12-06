export function rechtslink(seite, sprache = 'de') {
  return `/?recht=${seite}&lang=${sprache}`
}

export const nutzungsbedingungenVersion = '2026-12-06-entwurf-1'

export const rechtstexte = {
  de: {
    impressum: {
      titel: 'Impressum',
      abschnitte: [
        ['Diensteanbieter und Kontakt', 'Die für CHARWALI bestätigten Angaben zum Diensteanbieter werden hier aus der Veröffentlichungskonfiguration angezeigt. Grundlage für die Prüfung der Anbieterkennzeichnung ist § 5 DDG.'],
        ['Offene Angaben', 'Vor Veröffentlichung wird geprüft, ob weitere Kontaktangaben, Register- oder Steueridentifikationsnummern, eine verantwortliche Person nach § 18 Abs. 2 MStV oder Hinweise nach dem VSBG anzugeben sind. Die Anwendbarkeit und etwaige Angaben sind noch nicht bestätigt.'],
      ],
    },
    datenschutz: {
      titel: 'Datenschutzerklärung',
      abschnitte: [
        ['Verantwortlicher und Kontakt', 'Verantwortlich für die Verarbeitung bei CHARWALI ist der im Impressum konfigurierte Betreiber. Über die dort genannte E-Mail-Adresse erreichst du ihn auch für Datenschutzanfragen.'],
        ['Konto und Zugang', 'Für Registrierung, Anmeldung und Passwort-Wiederherstellung werden E-Mail-Adresse, Spieler-ID und Authentifizierungsdaten verarbeitet. Supabase Auth verwaltet das Passwort als Hash und versendet Bestätigungs- und Wiederherstellungslinks über den konfigurierten Maildienst. Die Wiederherstellung dient dem Zugang zum bestehenden Konto. Vorgeschlagene Rechtsgrundlage für den Spielzugang ist Art. 6 Abs. 1 lit. b DSGVO.'],
        ['Spielerprofil und Spielbetrieb', 'Spielername, freiwilliges Profilfoto und Länderangabe können anderen Spielern im Spiel angezeigt werden. Spieler-ID, Tischzuordnung, Spielergebnisse, Karten, Spielstände, Token-Guthaben und virtuelle Gebührenbuchungen werden für Durchführung, Abrechnung und Nachvollziehbarkeit der Partien verarbeitet. Das technische Zugriffsmodell beschränkt private Karten und Guthaben auf die jeweils berechtigten Personen. Die Spielabwicklung stützt sich im Entwurf auf Art. 6 Abs. 1 lit. b DSGVO. Für Schutz vor Missbrauch und Abrechnungsprüfungen wird Art. 6 Abs. 1 lit. f DSGVO als Grundlage geprüft.'],
        ['Tischchat, Meldungen und Feedback', 'Chat und Smileys sind für berechtigte Spieler am selben Tisch gedacht. Ein Serverjob löscht Chatnachrichten ab 24 Stunden und Smileys ab 5 Minuten aus der aktiven Datenbank. Bei einer Meldung wird der Inhalt mit Fallinformationen getrennt für die Administration gespeichert. Offene Fälle und Fälle in Bearbeitung bleiben für die Bearbeitung erhalten. Erledigte Meldungen und Feedback werden 90 Tage nach Abschluss gelöscht. Für die Moderation wird als berechtigtes Interesse ein fairer und sicherer Spielbetrieb zugrunde gelegt (Art. 6 Abs. 1 lit. f DSGVO, vorbehaltlich der Prüfung vor Freigabe).'],
        ['Hosting, Empfänger und E-Mails', 'Vercel ist für die Auslieferung der Website vorgesehen und Supabase für Authentifizierung, Datenbank und Backend. Beim Abruf können technische Daten wie IP-Adresse, Geräteinformationen, Zeitpunkt und Fehlerdaten anfallen. Der konfigurierte Maildienst verarbeitet Adressen und Auth-Nachrichten zur Zustellung. Vertragspartner, Auftragsverarbeitung, Projektregion, Mailanbieter, Unterauftragsverarbeiter sowie Protokoll- und Speicherdauern sind vor Veröffentlichung zu bestätigen.'],
        ['Cookies und Browserspeicher', 'Die Anwendung speichert die Supabase-Anmeldesitzung und die Wiederaufnahme eines Tisches in Session Storage. Local Storage kann Einstellungen zur Lobbymusik und einen lokalen Administrations-Anzeigenamen speichern. Das Löschen des Browserspeichers entfernt diese lokalen Informationen. Die Website bindet in diesem Stand keine kommerzielle Werbung oder Analyse-Cookies ein. Für die endgültige Konfiguration sind alle Cookies und sonstigen Speicherzugriffe zu inventarisieren. Technisch notwendige Zugriffe werden nach § 25 Abs. 2 Nr. 2 TDDDG geprüft, andere Zugriffe nach § 25 Abs. 1 TDDDG, soweit anwendbar.'],
        ['Externe Links zu YouTube', 'YouTube-Angebote sind als freiwillige externe Links eingebunden. Erst wenn du einen Link öffnest, rufst du YouTube auf. Dort gelten die Datenschutzregeln des Anbieters, einschließlich möglicher Cookies und internationaler Datenübermittlungen. Das CHARWALI-Informationsvideo wird separat über die Website ausgeliefert.'],
        ['Speicherung, Sicherungen und Kontolöschung', 'Kontodaten werden für die Bereitstellung des Kontos benötigt. Eine Kontolöschung kannst du über die Betreiber-E-Mail beantragen. Vor der Bearbeitung kann eine angemessene Identitätsprüfung erfolgen. Verbleibende Daten sind zu löschen oder zu anonymisieren, soweit keine begründete Aufbewahrungspflicht oder Ausnahme besteht. Fristen für Konten, Spiel- und Gebührenprotokolle, Sicherungen sowie der operative Lösch- und Wiederherstellungsprozess sind vor Freigabe festzulegen. Bereits gelöschte Inhalte können bis zum Ablauf der separaten Sicherungsfrist in Backups verbleiben.'],
        ['Internationale Datenübermittlung', 'Je nach gewählter Region und Unterauftragsverarbeitung kann Zugriff aus Staaten außerhalb des EWR stattfinden. Vor Freigabe sind Empfänger, Staaten und Übermittlungsgrundlagen zu prüfen. Je nach Empfänger kommen ein Angemessenheitsbeschluss oder geeignete Garantien wie Standardvertragsklauseln und erforderliche ergänzende Maßnahmen in Betracht. Eine bestimmte Region oder Übermittlungsgarantie ist noch nicht bestätigt.'],
        ['Deine Rechte', 'Nach Maßgabe der DSGVO kannst du Auskunft, Berichtigung, Löschung, Einschränkung und Datenübertragbarkeit verlangen sowie gegen bestimmte Verarbeitungen Widerspruch einlegen. Eine erteilte Einwilligung kannst du mit Wirkung für die Zukunft widerrufen. Du kannst dich bei einer Datenschutzaufsichtsbehörde beschweren, etwa am Wohnort oder in Nordrhein-Westfalen bei der LDI NRW.'],
      ],
    },
    nutzungsbedingungen: {
      titel: 'Nutzungsbedingungen',
      abschnitte: [
        ['Kostenloses Konto', 'Die Registrierung ist kostenlos. Neu angelegte Spielerkonten erhalten einmalig 100 Start-Token. Verwende eine E-Mail-Adresse, auf die du Zugriff hast, und schütze deine Anmeldedaten. Melde vermuteten Zugriff durch Dritte über die Betreiber-E-Mail.'],
        ['Virtuelle Token', 'Token sind ausschließlich virtuelle Spieleinheiten in CHARWALI. Sie haben keinen Geldwert. Es gibt keine Echtgeld-Auszahlung und keinen Umtausch in Geld. Kostenpflichtige Token-Käufe und kommerzielle Werbung sind für die Veröffentlichung deaktiviert.'],
        ['Spielregeln und virtuelle Spielgebühr', 'Die Lobby zeigt Einsatz und Tisch vor dem Beitritt. Gespielt wird nach den im Spiel angezeigten Regeln und Fristen. Bei regulären Auszahlungen beträgt die virtuelle Spielgebühr 5 % der Bruttoauszahlungen einer Hand. Das Spiel berücksichtigt dabei ganze Token. Die Buchung erfolgt in virtuellen Token.'],
        ['Fairness und Umgang miteinander', 'Spiele fair und behandle andere respektvoll. Beleidigungen, Hassrede, Belästigung, Spam und das Veröffentlichen fremder personenbezogener Daten sind untersagt. Nutze Chat und Smileys fair. Um Absprachen zu begrenzen, sind sie während einer laufenden Hand gesperrt. Du kannst Spieler stummschalten und Inhalte melden.'],
        ['Manipulation und Missbrauch', 'Absprachen, die Nutzung fremder Konten, automatisiertes Spielen zur Vorteilsnahme und die gezielte Ausnutzung technischer Fehler oder von Mehrfachkonten sind untersagt. Bei begründetem Verdacht kann der Betreiber Vorgänge prüfen und angemessene Maßnahmen treffen, etwa eine vorübergehende Einschränkung. Meldungen und Einwände können über die Betreiber-E-Mail eingereicht werden.'],
        ['Verbindungsabbrüche und automatische Aktionen', 'Vor der Einsatzbuchung kann ein Sitz 60 Sekunden nach dem letzten serverseitigen Lebenszeichen freigegeben werden. Für gebuchte Hände gelten die serverseitigen Verteil-, Sortier-, Aufdeck- und Ersatzspielerregeln auch bei geschlossenem Browser. Automatische Aktionen dienen dem Abschluss der Hand. Wenn alle vier Spieler die Aufdeckfristen einer Runde versäumen, wird nach der bestehenden Abbruchregel der restliche virtuelle Topf einmal als Gebühr gebucht und der Tisch freigegeben.'],
        ['Änderungen und Kontakt', 'Bei Fragen zur Nutzung oder zur Beendigung des Kontos steht die E-Mail-Adresse im Impressum zur Verfügung. Gesetzliche Rechte bleiben unberührt. Die Bedingungen und ihre englische Fassung werden vor der Veröffentlichung gemeinsam geprüft.'],
      ],
    },
  },
  en: {
    impressum: {
      titel: 'Legal notice',
      abschnitte: [
        ['Service provider and contact', 'The operator details confirmed for CHARWALI are displayed here from the release configuration. Section 5 of the German Digital Services Act (DDG) forms the basis for reviewing the provider disclosure.'],
        ['Items to confirm', 'Before publication, the operator will check whether further contact details, registration or tax identification numbers, a person responsible under section 18(2) MStV, or consumer dispute information under the VSBG must be displayed. Applicability and any additional details remain to be confirmed.'],
      ],
    },
    datenschutz: {
      titel: 'Privacy policy',
      abschnitte: [
        ['Controller and contact', 'The CHARWALI operator configured in the legal notice is the controller. Use the email address shown there for privacy enquiries.'],
        ['Account and access', 'Registration, sign-in and password recovery involve your email address, player ID and authentication data. Supabase Auth stores passwords as hashes and uses the configured mail service to send confirmation and recovery links. Recovery provides access to an existing account. The proposed legal basis for game access is Article 6(1)(b) GDPR.'],
        ['Player profile and games', 'Your player name, optional photo and country may be visible to other players. Player IDs, seating, game outcomes, cards, game state, token balances and virtual fees are processed to operate and account for games. Access controls restrict private cards and balances to authorised persons. The draft identifies Article 6(1)(b) GDPR as the basis for running games. Article 6(1)(f) GDPR is under review for abuse prevention and accounting checks.'],
        ['Table chat, reports and feedback', 'Chat and reactions are available to eligible players at the same table. A server job deletes chat messages from the active database after 24 hours and reactions after 5 minutes. Reported content and case details are stored separately for administration. Open cases remain available for handling. Completed reports and feedback are deleted 90 days after closure. The draft identifies fair and safe play as the legitimate interest in moderation under Article 6(1)(f) GDPR, subject to review before release.'],
        ['Hosting, recipients and email', 'Vercel is intended to deliver the website and Supabase to provide authentication, database and backend services. Requests can produce technical data such as IP addresses, device details, timestamps and errors. The configured mail service processes addresses and authentication messages for delivery. Contracting entities, processing arrangements, regions, the mail provider, subprocessors, and log and retention periods must be confirmed before release.'],
        ['Cookies and browser storage', 'The app uses Session Storage for the Supabase session and table recovery. Local Storage may hold lobby music preferences and a local administrator display name. Clearing browser storage removes this local information. This version does not embed commercial advertising or analytics cookies. All cookies and storage access must be inventoried for the final setup. Strictly necessary access is reviewed under section 25(2)(2) TDDDG and other access under section 25(1), where applicable.'],
        ['External YouTube links', 'YouTube links are optional. Opening a link takes you to YouTube. Its own privacy rules then apply, including possible cookies and international transfers. The CHARWALI information video is served separately by the website.'],
        ['Retention, backups and account deletion', 'Account data is necessary to provide the account. To request deletion, contact the operator by email. Reasonable identity verification may be required. Remaining data must be deleted or anonymised unless a justified retention requirement or exception applies. Retention for accounts, game and virtual fee records, and backups, as well as deletion and restoration procedures, must be determined before release. Previously deleted content may remain in backups until those backups expire.'],
        ['International transfers', 'Depending on the chosen region and subprocessors, data may be accessed from outside the EEA. Recipients, countries and transfer grounds must be verified before release. Possible grounds include an adequacy decision or appropriate safeguards such as standard contractual clauses and any necessary supplementary measures. Specific regions and transfer safeguards remain unconfirmed.'],
        ['Your rights', 'Subject to the GDPR, you may request access, rectification, erasure, restriction or portability and object to certain processing. You may withdraw consent with future effect. You may complain to a data protection authority, for example where you live or to the LDI NRW in North Rhine-Westphalia.'],
      ],
    },
    nutzungsbedingungen: {
      titel: 'Terms of use',
      abschnitte: [
        ['Free account', 'Registration is free. Newly created player accounts receive 100 starting tokens once. Use an email address you control, protect your login details and report suspected unauthorised access to the operator.'],
        ['Virtual tokens', 'Tokens are virtual game units used only in CHARWALI. They have no monetary value and cannot be cashed out or exchanged for money. Paid token purchases and commercial advertising are disabled for release.'],
        ['Game rules and virtual fee', 'The lobby displays the stake and table before you join. Play is governed by the rules and deadlines shown in the game. Regular payouts carry a virtual fee of 5% of the hand’s gross payouts, calculated in whole tokens. The fee is charged in virtual tokens.'],
        ['Fair play and communication', 'Play fairly and treat others respectfully. Abuse, hate speech, harassment, spam and publishing other people’s personal data are prohibited. Use chat and reactions fairly. They are unavailable during a hand to limit collusion. Players can mute others and report content.'],
        ['Manipulation and abuse', 'Collusion, use of someone else’s account, automation for an unfair advantage, and deliberately exploiting bugs or multiple accounts are prohibited. On reasonable grounds, the operator may review an incident and apply proportionate measures such as temporary restrictions. You can submit reports or objections to the operator by email.'],
        ['Disconnections and automatic actions', 'Before a stake is charged, a seat may be released 60 seconds after the last signal received by the server. Once a hand is booked, the server’s dealing, sorting, reveal and replacement rules continue with browsers closed. If all four players miss their reveal deadlines in a round, the existing abandonment rule records the remaining virtual pot as a fee once and releases the table.'],
        ['Changes and contact', 'For questions about using or closing your account, use the email address in the legal notice. Statutory rights remain unaffected. The German terms and this English version will be reviewed together before publication.'],
      ],
    },
  },
}
