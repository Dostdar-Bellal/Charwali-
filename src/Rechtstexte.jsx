import { rechtslink, rechtstexte } from './rechtstexte.js'
import './Rechtstexte.css'

const betreiber = {
  name: import.meta.env.VITE_CHARWALI_BETREIBER_NAME?.trim(),
  strasse: import.meta.env.VITE_CHARWALI_BETREIBER_STRASSE?.trim(),
  ort: import.meta.env.VITE_CHARWALI_BETREIBER_ORT?.trim(),
  land: import.meta.env.VITE_CHARWALI_BETREIBER_LAND?.trim(),
  email: import.meta.env.VITE_CHARWALI_BETREIBER_EMAIL?.trim(),
}
const betreiberVollstaendig = Object.values(betreiber).every(Boolean) &&
  /^[^\s@?&#]+@[^\s@?&#]+\.[^\s@?&#]+$/.test(betreiber.email)

export function KontoKontakt({ sprache = 'de' }) {
  const englisch = sprache === 'en'
  const anliegen = englisch
    ? ['Help with account restoration', 'Appeal a suspension', 'Request data erasure']
    : ['Hilfe zur Wiederherstellung', 'Einspruch gegen eine Sperre', 'Datenlöschung beantragen']
  return <details>
    <summary>{englisch ? 'Account support' : 'Kontohilfe'}</summary>
    <p>{englisch
      ? 'Sign in within 30 days of voluntary deactivation to restore your account. For help, contact the operator by email. Never send passwords or login codes.'
      : 'Melde dich innerhalb von 30 Tagen nach der Deaktivierung an, um dein Konto wiederherzustellen. Bei Problemen hilft der Betreiber per E-Mail. Sende keine Passwörter oder Anmeldecodes.'}</p>
    {betreiberVollstaendig ? <ul>{anliegen.map(text => <li key={text}>
      <a href={`mailto:${encodeURIComponent(betreiber.email).replace('%40', '@')}?subject=${encodeURIComponent('CHARWALI – ' + text)}`}>{text}</a>
    </li>)}</ul> : <a href={rechtslink('impressum', sprache)}>{rechtstexte[sprache].impressum.titel}</a>}
  </details>
}

export function RechtLinks({ sprache = 'de', bezeichnung }) {
  const dokumente = rechtstexte[sprache]
  return <nav className="recht-links" aria-label={bezeichnung ?? (sprache === 'en' ? 'Legal information' : 'Rechtliche Informationen')}>
    {Object.entries(dokumente).map(([seite, dokument]) =>
      <a key={seite} href={rechtslink(seite, sprache)}>{dokument.titel}</a>)}
  </nav>
}

export default function Rechtsseite({ seite, sprache }) {
  const dokument = Object.hasOwn(rechtstexte[sprache], seite) ? rechtstexte[sprache][seite] : null
  const englisch = sprache === 'en'

  return <main className="charwali recht-seite" lang={sprache}>
    <header className="kopf"><h1>CHARWALI</h1></header>
    <a className="recht-zurueck" href="/">{englisch ? 'Back to CHARWALI' : 'Zurück zu CHARWALI'}</a>
    <RechtLinks sprache={sprache} />
    {dokument ? <article aria-labelledby="recht-titel">
      <p className="recht-entwurf">{englisch ? 'Draft · pending legal approval' : 'Entwurf · rechtliche Freigabe ausstehend'}</p>
      <h2 id="recht-titel">{dokument.titel}</h2>
      <nav className="recht-links" aria-label={englisch ? 'Language' : 'Sprache'}>
        <a href={rechtslink(seite, 'de')} lang="de" hrefLang="de" aria-current={!englisch ? 'page' : undefined}>Deutsch</a>
        <a href={rechtslink(seite, 'en')} lang="en" hrefLang="en" aria-current={englisch ? 'page' : undefined}>English</a>
      </nav>
      {seite === 'nutzungsbedingungen' && <KontoKontakt sprache={sprache} />}
      {dokument.abschnitte.map(([titel, text], index) => <section key={titel}>
        <h3>{titel}</h3>
        <p>{text}</p>
        {index === 0 && seite === 'impressum' && (betreiberVollstaendig ? <address>
          {betreiber.name}<br />
          {betreiber.strasse}<br />
          {betreiber.ort}<br />
          {betreiber.land}<br />
          <a href={`mailto:${encodeURIComponent(betreiber.email).replace('%40', '@')}`}>{betreiber.email}</a>
        </address> : <p>{englisch
          ? 'Operator name, address and email are pending release configuration.'
          : 'Name, Anschrift und E-Mail werden über die Veröffentlichungskonfiguration ergänzt.'}</p>)}
        {index === 0 && seite === 'datenschutz' &&
          <p><a href={rechtslink('impressum', sprache)}>{englisch ? 'Controller contact details' : 'Kontaktdaten im Impressum'}</a></p>}
      </section>)}
    </article> : <p role="status">{englisch ? 'Legal document not found.' : 'Rechtstext wurde nicht gefunden.'}</p>}
  </main>
}
