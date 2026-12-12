import { Passwortfeld } from './Passwortfeld.jsx'
import { mindestlaenge, passwortfehler } from './passwort.js'
import { useRef, useState } from 'react'
import { passwortWiederherstellungsPfad, wiederherstellungsClient } from './supabaseClient.js'
import './PasswortWiederherstellung.css'

const versandHinweis = 'Wenn zu dieser E-Mail-Adresse ein Konto gehört, erhältst du einen Link zum Zurücksetzen. Prüfe auch den Spam-Ordner.'
const linkFehler = 'Dieser Wiederherstellungslink ist ungültig, abgelaufen oder wurde bereits verwendet. Fordere bitte einen neuen Link an.'

export function PasswortVergessen({ anmeldeEmail }) {
  const [offen, setOffen] = useState(false)
  const [email, setEmail] = useState('')
  const [sendet, setSendet] = useState(false)
  const recovery = useRef(null)
  const [meldung, setMeldung] = useState('')

  async function linkSenden(event) {
    event.preventDefault()
    if (sendet) return
    if (!event.currentTarget.elements.namedItem('passwort-email').validity.valid) {
      setMeldung('Bitte gib eine gültige E-Mail-Adresse ein.')
      return
    }

    setSendet(true)
    setMeldung('')
    try {
      const client = recovery.current ??= wiederherstellungsClient()
      await client.auth.resetPasswordForEmail(email.trim(), {
        redirectTo: new URL(passwortWiederherstellungsPfad, window.location.origin).href,
      })
    } catch {
      // Auch Transportfehler bekommen die neutrale Rückmeldung.
    } finally {
      // Die öffentliche Rückmeldung darf keinen Rückschluss auf ein Konto erlauben.
      setMeldung(versandHinweis)
      setSendet(false)
    }
  }

  return <div className="passwort-anforderung">
    <button type="button" aria-expanded={offen} aria-controls="passwort-link-formular" onClick={() => {
      if (!offen && !email) setEmail(anmeldeEmail)
      setOffen(!offen)
    }}>Passwort vergessen?</button>
    <form id="passwort-link-formular" hidden={!offen} noValidate onSubmit={linkSenden}>
      <label htmlFor="passwort-email">E-Mail für den Wiederherstellungslink</label>
      <input id="passwort-email" type="email" autoComplete="email" required maxLength={254}
        value={email} onChange={(event) => setEmail(event.target.value)} />
      <button type="submit" disabled={sendet}>{sendet ? 'Wird gesendet …' : 'Wiederherstellungslink anfordern'}</button>
      {meldung && <p role="status">{meldung}</p>}
    </form>
  </div>
}

export function NeuesPasswort({ tokenHash }) {
  const recovery = useRef(null)
  const verifiziert = useRef(false)
  const [zustand, setZustand] = useState(tokenHash && /^[A-Za-z0-9_-]{20,128}$/.test(tokenHash) ? 'bereit' : 'ungueltig')
  const [passwort, setPasswort] = useState('')
  const [bestaetigung, setBestaetigung] = useState('')
  const [meldung, setMeldung] = useState('')

  async function speichern(event) {
    event.preventDefault()
    if (zustand !== 'bereit') return
    const fehler = passwortfehler(passwort)
    if (fehler) {
      setMeldung(fehler)
      return
    }
    if (passwort !== bestaetigung) {
      setMeldung('Die beiden Passwörter stimmen nicht überein.')
      return
    }

    setZustand('speichert')
    setMeldung('')
    try {
      const client = recovery.current ??= wiederherstellungsClient()
      if (!verifiziert.current) {
        const { data, error } = await client.auth.verifyOtp({ token_hash: tokenHash, type: 'recovery' })
        if (error || !data?.session) {
          if (error && (error.status === 0 || error.status >= 500)) {
            setMeldung('Der Wiederherstellungslink konnte gerade nicht geprüft werden. Versuche es erneut.')
            setZustand('bereit')
          } else {
            setZustand('ungueltig')
          }
          return
        }
        verifiziert.current = true
      }

      const { error } = await client.auth.updateUser({ password: passwort })
      if (error) {
        if (error.status === 401 || error.code === 'session_not_found' || error.code === 'session_expired') {
          setZustand('ungueltig')
          return
        }
        setMeldung(error.code === 'same_password'
          ? 'Wähle ein Passwort, das sich vom bisherigen unterscheidet.'
          : error.code === 'weak_password'
            ? 'Dieses Passwort ist zu schwach. Wähle eine längere, schwer zu erratende Kombination.'
            : 'Das Passwort konnte gerade nicht gespeichert werden. Versuche es erneut.')
        setZustand('bereit')
        return
      }

      setPasswort('')
      setBestaetigung('')
      setZustand('fertig')
      // Nur die temporäre Sitzung dieses Links beenden.
      void client.auth.signOut({ scope: 'local' }).catch(() => {})
    } catch {
      setMeldung('Die Wiederherstellung ist gerade nicht erreichbar. Versuche es erneut.')
      setZustand('bereit')
    }
  }

  return <main className="charwali">
    <header className="kopf"><h1>CHARWALI</h1></header>
    <section className="anmeldung passwort-reset" aria-labelledby="passwort-titel">
      <h2 id="passwort-titel">Neues Passwort festlegen</h2>
      {zustand === 'ungueltig' && <p role="alert">{linkFehler}</p>}
      {zustand === 'fertig' && <p role="status">Dein Passwort wurde geändert. Du kannst dich jetzt mit dem neuen Passwort anmelden.</p>}
      {(zustand === 'bereit' || zustand === 'speichert') && <form noValidate onSubmit={speichern}>
        <small>Mindestens {mindestlaenge} Zeichen, maximal 72 UTF-8-Bytes.</small>
        <label htmlFor="neues-passwort">Neues Passwort</label>
        <Passwortfeld id="neues-passwort" bezeichnung="Neues Passwort" autoComplete="new-password" required
          value={passwort} onChange={(event) => setPasswort(event.target.value)} />
        <label htmlFor="passwort-bestaetigen">Neues Passwort bestätigen</label>
        <Passwortfeld id="passwort-bestaetigen" bezeichnung="Passwortwiederholung" autoComplete="new-password" required
          value={bestaetigung} onChange={(event) => setBestaetigung(event.target.value)} />
        <button type="submit" disabled={zustand === 'speichert'}>
          {zustand === 'speichert' ? 'Wird gespeichert …' : 'Passwort speichern'}
        </button>
        {meldung && <p role="alert">{meldung}</p>}
      </form>}
      <a href="/">Zur Anmeldung</a>
      {zustand === 'ungueltig' && <p>Wähle dort „Passwort vergessen?“, um einen neuen Link anzufordern.</p>}
    </section>
  </main>
}
