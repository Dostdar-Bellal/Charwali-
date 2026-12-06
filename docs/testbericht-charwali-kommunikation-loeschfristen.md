# CHARWALI · Löschfristen für Tischkommunikation und Moderation

**Branch** `codex/charwali-tischfreigabe` · **Ausgangscommit** `106bc95`

## Aufbewahrung

| Datentyp | Frist und Verarbeitung |
| --- | --- |
| Freitext im Tischchat | 24 Stunden ab Speicherung. Danach ist die Nachricht nicht mehr abrufbar und der nächste reguläre Löschlauf entfernt ihre Datenbankzeile. |
| Smiley im Tischchat | 5 Minuten ab Speicherung. Danach wird sein Original wie eine Chatnachricht gelöscht. Die kurze Anzeige neben dem Spielernamen hat eine eigene Dauer. |
| Offene oder in Bearbeitung befindliche Meldung | Die bestehende private Moderationstabelle hält eine Kopie des gemeldeten Inhalts mit Zeit, Tisch und Absendername. Die stabile Konto-ID des gemeldeten Spielers wird ebenfalls aufbewahrt, bei Altberichten soweit das Original noch vorhanden ist. Die Kopie bleibt bis zum Abschluss der Bearbeitung erhalten, auch wenn das Original gelöscht wurde. |
| Offenes oder in Bearbeitung befindliches Feedback | Bleibt für die Bearbeitung erhalten. Die Administration prüft offene Fälle mindestens monatlich und schließt abgeschlossene oder nicht weiter benötigte Fälle. |
| Erledigte Meldung oder erledigtes Feedback | Die Löschung erfolgt nach 90 Tagen ab Abschluss. Bei Wiedereröffnung wird das Abschlussdatum entfernt. Ein erneuter Abschluss startet die Frist neu. Eine wiederholte Speicherung des Status „erledigt“ verlängert die laufende Frist nicht. Für bereits erledigte Altbestände ohne Abschlussdatum beginnt die Frist am Installationstag. |

Die 90 Tage sind die in dieser Änderung gewählte Moderationsfrist. Für einen notwendigen längeren Nachweis kann die Administration den Fall begründet in Bearbeitung halten und regelmäßig erneut prüfen. Die jeweiligen Löschfristen und Zugriffsrollen sind vor Veröffentlichung mit den Datenschutzinformationen abzugleichen. Berichte und Feedback bleiben in der geschützten Administration. Exporte und Kopien sind auf den erforderlichen Kreis zu begrenzen und in denselben Löschprozess einzubeziehen.

Die Löschung entfernt die Inhalte aus der aktiven Datenbank per SQL-`DELETE`. Bereits vorhandene Sicherungen können sie bis zum Ablauf der separaten Sicherungsfrist enthalten. Bei einer Wiederherstellung ist die Bereinigung erneut auszuführen, bevor Chat und Administration freigegeben werden. Die betriebliche Backup-Frist liegt in der jeweiligen Supabase-Konfiguration.

## Betrieb und Schutz

- Die separate Migration `202612060008_charwali_kommunikation_loeschfristen.sql` registriert den `pg_cron`-Job `charwali-kommunikation-loeschen` alle 10 Sekunden. Der Worker braucht keine Auth-Sitzung und verarbeitet höchstens 1.000 Zeilen je Kategorie und Lauf. Kurzfristig gesperrte Zeilen werden übersprungen und im Folgelauf erneut berücksichtigt.
- Eine fristgerecht angenommene Meldung hält das Original unter einer Zeilensperre, bis ihre Kopie gespeichert wurde. Die Prüfung der Meldbarkeit folgt dem vorhandenen Chat- und Smiley-Verlaufsfenster. Eine abgelaufene Originalzeile muss für eine bereits gespeicherte Meldung nicht erhalten bleiben.
- Spieler können weder Zeilen direkt löschen noch den Worker aufrufen. Der Löschpfad berührt ausschließlich Tischkommunikation und erledigte Rückmeldungen.
- Bei der späteren Installation muss `pg_cron` verfügbar sein. Im Zielsystem den aktiven Job, kürzlich erfolgreiche Läufe und das Alter der ältesten noch abgelaufenen Zeilen kontrollieren. Bei Ausfall des Jobs oder wachsendem Rückstand den Job prüfen. Eine vorhandene offene Meldung wird dadurch weiterhin aufbewahrt.

Die Job- und Laufkontrolle kann mit einer autorisierten Datenbankrolle lesend erfolgen. Das Ergebnis enthält weder Chattexte noch Spielerdaten.

```sql
select j.jobname, j.schedule, j.active, d.start_time, d.end_time, d.status
from cron.job j
left join lateral (
  select start_time, end_time, status
  from cron.job_run_details
  where jobid=j.jobid
  order by start_time desc
  limit 5
) d on true
where j.jobname='charwali-kommunikation-loeschen';
```

## Tests und Wiederholung

```sh
bash tests/kommunikationsloeschung/cron.sh
bash tests/lobby/datenbank-regression.sh
```

Der Cron-Test richtet einen isolierten PostgreSQL-16-Container mit echtem `pg_cron` ein. Er prüft alte und frische Nachrichten und Smileys, offene und erledigte Fälle, Wiedereröffnung, die Rechte der API-Rollen und eine Meldung unmittelbar vor Ablauf. Während einer zweiten Transaktion startet ein authentifizierter Testgeber regulär eine Hand, hält die Transaktion offen und rollt sie anschließend zurück. Der Löschjob arbeitet während dieser Transaktionen und entfernt die gesperrte Originalnachricht erst im Folgelauf. Die Belegkopie bleibt erhalten.

| Prüfung | Erwartetes und überprüftes Ergebnis |
| --- | --- |
| Altersgrenzen | Freitext mit 23 Stunden und ein frischer Smiley bleiben gespeichert. Die älteren Vergleichszeilen werden per SQL gelöscht. Ein abgelaufener Smiley ist bereits vor dem Lauf nicht mehr meldbar. |
| Beweise und Löschung | Zwei vorab gemeldete Originale verschwinden. Ihre privaten Belegkopien und die gemeldete Konto-ID bleiben erhalten. Eine unmittelbar vor Ablauf angenommene dritte Meldung übersteht das Löschen ihres Originals im Folgelauf. |
| Moderationsbestand | Offene, wiedereröffnete und noch frische erledigte Fälle bleiben erhalten. Bestätigt sind Löschungen für eine seit mehr als 90 Tagen erledigte Meldung und ein ebenso altes Feedback. |
| Rollen und Parallelität | Normale Spieler können fremde Inhalte nicht löschen. Der Cron-Job bearbeitet freie Löschkandidaten, während ein Meldevorgang und eine reguläre Spielaktion ihre Transaktionen offen halten. |

Ein vollständiger Zeilenvergleich der betroffenen Testbestände bestätigt identische Auth-Konten, Profile, Guthaben, Gebühren, Tische, Sitze, Spiele und Karten einschließlich einer bereits laufenden Hand mit gebuchtem Topf. Die Datenbanktests laufen mit synthetischen Konten. Es gab keinen Merge, kein Deployment und keinen Zugriff auf die Online-Datenbank.
