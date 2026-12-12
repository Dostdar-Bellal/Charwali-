import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'
import { KontoKontakt, RechtLinks } from './Rechtstexte.jsx'
import { nutzungsbedingungenVersion, rechtslink } from './rechtstexte.js'

export default function KontoZugang({ children }) {
  const [status, setzen] = useState(null)
  const [fehler, melden] = useState('')
  const [wartet, warten] = useState(true)
  const [alter, alterSetzen] = useState(false)
  const [akzeptiert, akzeptieren] = useState(false)
  const [abruf, laden] = useState(0)

  useEffect(() => {
    let aktuell = true
    async function lesen() {
      try {
        const { data, error } = await supabase.rpc('charwali_konto_status')
        if (error || !data?.spieler_name || typeof data.deaktiviert !== 'boolean' ||
          typeof data.bestaetigung_erforderlich !== 'boolean') throw new Error()
        if (aktuell) setzen(data)
      } catch {
        if (aktuell) melden('Kontostatus konnte nicht geladen werden.')
      } finally {
        if (aktuell) warten(false)
      }
    }
    void lesen()
    return () => { aktuell = false }
  }, [abruf])

  function aktualisieren() {
    warten(true)
    melden('')
    setzen(null)
    laden(n => n + 1)
  }

  async function aendern(rpc, parameter) {
    warten(true)
    melden('')
    try {
      const { error } = await supabase.rpc(rpc, parameter)
      if (error) throw error
      aktualisieren()
    } catch (error) {
      melden(error.message?.startsWith('Verlasse zuerst den Spieltisch') ? error.message :
        'Änderung nicht bestätigt. Bitte aktualisiere den Kontostatus.')
      warten(false)
    }
  }

  const passend = status?.bedingungen_version === nutzungsbedingungenVersion
  if (status && !status.deaktiviert && passend && !status.bestaetigung_erforderlich) {
    return children(() => {
      if (window.confirm('Konto deaktivieren? Du kannst es nach der Anmeldung innerhalb von 30 Tagen wiederherstellen. Dies ist keine Löschung.')) {
        void aendern('charwali_konto_deaktivieren')
      }
    }, wartet, fehler, aktualisieren)
  }

  return <main className="charwali"><section className="spielehalle">
    <h1>CHARWALI · Spielerkonto</h1>
    {wartet && <p role="status">Kontostatus wird aktualisiert …</p>}
    {fehler && <p role="alert">{fehler}</p>}
    {status?.deaktiviert ? <>
      <p>Dein Konto ist deaktiviert.</p>
      {status.wiederherstellung_moeglich === true ? <>
        <p>Wiederherstellung möglich bis {new Date(status.wiederherstellbar_bis).toLocaleString('de-DE', { timeZoneName: 'short' })}.</p>
        <button disabled={wartet} onClick={() => aendern('charwali_konto_wiederherstellen')}>Konto wiederherstellen</button>
      </> : <p>Die Wiederherstellungsfrist ist abgelaufen.</p>}
    </> : status && (passend ? <>
      <p>Bitte bestätige vor dem Spielen beide Angaben.</p>
      <label className="recht-bestaetigung"><input type="checkbox" checked={alter} onChange={e => alterSetzen(e.target.checked)} />Ich bin mindestens 18 Jahre alt.</label>
      <label className="recht-bestaetigung"><input type="checkbox" checked={akzeptiert} onChange={e => akzeptieren(e.target.checked)} />
        <span>Ich akzeptiere die <a target="_blank" rel="noopener noreferrer" href={rechtslink('nutzungsbedingungen')}>Nutzungsbedingungen</a> ({nutzungsbedingungenVersion}).</span>
      </label>
      <button disabled={wartet || !alter || !akzeptiert} onClick={() => aendern('charwali_konto_bestaetigen', {
        p_version: nutzungsbedingungenVersion, p_volljaehrig: alter, p_akzeptiert: akzeptiert,
      })}>Bestätigen</button>
    </> : <p>Die Version der Nutzungsbedingungen stimmt nicht mit dem Server überein. Bitte lade die Seite neu.</p>)}
    {fehler && <button disabled={wartet} onClick={aktualisieren}>Kontostatus aktualisieren</button>}
    <button onClick={async () => {
      const { error } = await supabase.auth.signOut({ scope: 'local' })
      if (error) melden('Abmeldung fehlgeschlagen.')
    }}>Abmelden</button>
    <KontoKontakt /><RechtLinks />
  </section></main>
}
