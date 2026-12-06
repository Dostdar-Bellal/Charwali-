import { useState } from 'react'
import { supabase } from './supabaseClient.js'

export const einladungParameter = 'tischeinladung'

export function EinladungEingeben({ oeffnen }) {
  const [code, setCode] = useState('')
  return (
    <form className="tischeinladung" onSubmit={(event) => {
      event.preventDefault()
      oeffnen(code.trim())
    }}>
      <label>Einladungscode für normale Spieltische <input value={code} onChange={(event) => setCode(event.target.value)} required /></label>
      <button type="submit">Einladung öffnen</button>
    </form>
  )
}

export default function Tischeinladung({ tisch, freiePlaetze, gesperrt }) {
  const [offen, setOffen] = useState(false)
  const [zahl, setZahl] = useState(1)
  const [einladung, setEinladung] = useState(null)
  const [meldung, setMeldung] = useState('')
  const [kopiert, setKopiert] = useState('')
  const [laedt, setLaedt] = useState(false)
  const verfuegbar = Math.min(3, freiePlaetze + (einladung?.reserviert ?? 0))
  const menge = Math.min(zahl, verfuegbar)
  let link
  if (einladung) {
    link = new URL(window.location.href)
    link.searchParams.set(einladungParameter, einladung.code)
  }

  async function erstellen(event) {
    event.preventDefault()
    if (gesperrt || menge < 1) return
    setLaedt(true)
    const { data, error } = await supabase.rpc('charwali_tischeinladung_erstellen', {
      p_tisch_id: tisch.id, p_plaetze: menge,
    })
    setLaedt(false)
    setMeldung(error?.message ?? '')
    if (data) {
      setEinladung(data)
      setKopiert('')
    }
  }

  async function kopieren(wert, feld) {
    try {
      await navigator.clipboard.writeText(wert)
      setKopiert(feld)
    } catch {
      setMeldung('Bitte markiere und kopiere den Text im Feld.')
    }
  }

  return (
    <section className="tischeinladung">
      <button type="button" aria-expanded={offen} disabled={gesperrt} onClick={() => setOffen(!offen)}>Freunde einladen</button>
      {offen && (
        <>
          <p>Tisch {tisch.kennung ?? tisch.nummer} · Einsatz {tisch.einsatz} Token · {freiePlaetze} freie Plätze</p>
          {(verfuegbar > 0 || gesperrt) && (
            <form onSubmit={erstellen}>
              <label>Plätze für 5 Minuten reservieren
                <select disabled={gesperrt} value={menge} onChange={(event) => setZahl(Number(event.target.value))}>
                  {Array.from({ length: verfuegbar }, (_, index) => (
                    <option key={index + 1}>{index + 1}</option>
                  ))}
                </select>
              </label>
              <button type="submit" disabled={gesperrt || laedt}>Einladung erstellen</button>
            </form>
          )}
          {link && (
            <>
              <label>Einladungscode <input value={einladung.code} disabled={gesperrt} readOnly onFocus={(event) => event.target.select()} /></label>
              <label>Einladungslink <input value={link.href} disabled={gesperrt} readOnly onFocus={(event) => event.target.select()} /></label>
              <button type="button" disabled={gesperrt} onClick={() => kopieren(einladung.code, 'code')}>
                {kopiert === 'code' ? 'Code kopiert' : 'Code kopieren'}
              </button>
              <button type="button" disabled={gesperrt} onClick={() => kopieren(link.href, 'link')}>
                {kopiert === 'link' ? 'Link kopiert' : 'Link kopieren'}
              </button>
              <p>Gültig bis {new Date(einladung.endet_am).toLocaleTimeString('de-DE', { hour: '2-digit', minute: '2-digit' })}</p>
            </>
          )}
          {meldung && <p role="status">{meldung}</p>}
        </>
      )}
    </section>
  )
}
