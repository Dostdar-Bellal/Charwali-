import { useEffect, useRef, useState } from 'react'
import { supabase } from './supabaseClient.js'
import './LobbyExtras.css'

const zeitraeume = [
  ['heute', 'Heute'], ['woche', 'Diese Woche'], ['monat', 'Dieser Monat'],
  ['jahr', 'Dieses Jahr'], ['gesamt', 'Insgesamt'],
]
const zahl = new Intl.NumberFormat('de-DE')
const datum = new Intl.DateTimeFormat('de-DE', {
  timeZone: 'Europe/Berlin', dateStyle: 'short', timeStyle: 'short',
})

function Administration({ schliessen }) {
  const [seite, setSeite] = useState(0)
  const [ansicht, setAnsicht] = useState(null)

  useEffect(() => {
    let aktiv = true
    supabase.rpc('charwali_administration', { p_seite: seite }).then(({ data, error }) => {
      if (aktiv) setAnsicht({ seite, data, error })
    })
    return () => { aktiv = false }
  }, [seite])

  const { data, error } = ansicht?.seite === seite ? ansicht : {}
  const zeilen = data ? [{ nummer: 'Alle Tische', ...data }, ...data.tische] : []

  return (
    <section className="lobby-extra" aria-labelledby="admin-titel">
      <div className="lobby-extra-kopf">
        <h3 id="admin-titel">Administration</h3>
        <button type="button" onClick={schliessen}>Schließen</button>
      </div>
      {error && <p role="alert">Die Gebührenübersicht konnte nicht geladen werden.</p>}
      {!data && !error && <p role="status">Gebührenübersicht wird geladen …</p>}
      {data && <>
        <h4>Einnahmen aus der Spielgebühr von 5 %</h4>
        <p>Alle Beträge in Token. Berichtszeitzone Europa/Berlin.</p>
        <div className="lobby-extra-tabelle" tabIndex={0} role="region" aria-label="Einnahmen je Tisch">
          <table>
            <thead><tr>
              <th scope="col">Spieltisch</th>
              {zeitraeume.map(([key, text]) => <th scope="col" key={key}>{text}</th>)}
              <th scope="col">Abgeschlossene Spiele</th>
            </tr></thead>
            <tbody>{zeilen.map(({ nummer, einnahmen, spiele }) => <tr key={nummer}>
              <th scope="row">{typeof nummer === 'number' ? 'Tisch ' + nummer : nummer}</th>
              {zeitraeume.map(([key]) => <td key={key}>{zahl.format(einnahmen?.[key] ?? 0)}</td>)}
              <td>{zahl.format(spiele)}</td>
            </tr>)}</tbody>
          </table>
        </div>
        <h4>Gebührenbuchungen ({zahl.format(data.buchungenAnzahl)})</h4>
        {data.buchungen.length === 0 ? <p>Auf dieser Seite gibt es keine Buchungen.</p> :
          <div className="lobby-extra-tabelle" tabIndex={0} role="region" aria-label="Gebührenbuchungen">
            <table>
              <thead><tr>{['Zeitpunkt', 'Tisch', 'Hand-ID', 'Runde', 'Brutto', 'Gebühr', 'Netto']
                .map((titel) => <th scope="col" key={titel}>{titel}</th>)}</tr></thead>
              <tbody>{data.buchungen.map((b) => <tr key={b.hand_id + '/' + b.runde}>
                <td>{datum.format(Date.parse(b.gebucht_am))}</td><td>{b.tisch_nummer ?? '–'}</td>
                <td>{b.hand_id}</td><td>{b.runde}</td>
                <td>{zahl.format(b.brutto)}</td><td>{zahl.format(b.gebuehr)}</td><td>{zahl.format(b.netto)}</td>
              </tr>)}</tbody>
            </table>
          </div>}
      </>}
      {(seite > 0 || data?.buchungenAnzahl > 25) && <div className="lobby-extra-aktionen">
        <button type="button" disabled={seite === 0} onClick={() => setSeite(seite - 1)}>Zurück</button>
        <span>Seite {seite + 1}</span>
        <button type="button" disabled={!data || (seite + 1) * 25 >= data.buchungenAnzahl}
          onClick={() => setSeite(seite + 1)}>Weiter</button>
      </div>}
    </section>
  )
}

const radFarben = ['#d4aa4f', '#215d41', '#9d3543', '#e8ca70', '#194631', '#78303e']

function spieleGewinnTon(audio) {
  if (audio?.state !== 'running') return
  const anfang = audio.currentTime
  for (const [index, frequenz] of [523.25, 659.25, 783.99].entries()) {
    const ton = audio.createOscillator()
    const lautstaerke = audio.createGain()
    const start = anfang + index * 0.11
    ton.frequency.value = frequenz
    lautstaerke.gain.setValueAtTime(0.08, start)
    lautstaerke.gain.exponentialRampToValueAtTime(0.001, start + 0.24)
    ton.connect(lautstaerke).connect(audio.destination)
    ton.start(start)
    ton.stop(start + 0.24)
  }
}

function Gluecksrad({ schliessen, guthabenAktualisieren }) {
  const [status, setStatus] = useState(null)
  const [ladeversuch, setLadeversuch] = useState(0)
  const [uhr, setUhr] = useState(0)
  const [winkel, setWinkel] = useState(0)
  const [dreht, setDreht] = useState(false)
  const [tonAn, setTonAn] = useState(true)
  const [meldung, setMeldung] = useState('')
  const [fehler, setFehler] = useState(false)
  const anfrage = useRef(null)
  const audio = useRef(null)
  const animation = useRef(null)
  const aktiv = useRef(false)

  useEffect(() => {
    aktiv.current = true
    return () => {
      aktiv.current = false
      clearTimeout(animation.current)
      void audio.current?.close()
      audio.current = null
    }
  }, [])

  useEffect(() => {
    let aktuell = true
    supabase.rpc('charwali_gluecksrad_status').then(({ data, error }) => {
      if (!aktuell) return
      if (error) {
        setMeldung('Das Glücksrad konnte nicht geladen werden.')
        setFehler(true)
        return
      }
      setUhr(performance.now())
      setStatus({ ...data, empfangen: performance.now() })
    })
    return () => { aktuell = false }
  }, [ladeversuch])

  useEffect(() => {
    const timer = setInterval(() => setUhr(performance.now()), 250)
    return () => clearInterval(timer)
  }, [])

  const wartezeit = status?.naechsterDreh
    ? Math.max(0, Math.ceil((Date.parse(status.naechsterDreh) - Date.parse(status.serverzeit)
      - Math.max(0, uhr - status.empfangen)) / 1000))
    : 0
  const countdown = [Math.floor(wartezeit / 3600), Math.floor(wartezeit / 60) % 60, wartezeit % 60]
    .map((wert) => String(wert).padStart(2, '0')).join(':')

  async function drehen() {
    if (dreht || wartezeit) return
    setDreht(true)
    setMeldung('')
    setFehler(false)
    if (tonAn) {
      try {
        audio.current ??= new AudioContext()
        void audio.current.resume().catch(() => {})
      } catch {
        // Das Rad funktioniert auch bei deaktiviertem Browser-Audio.
      }
    }

    anfrage.current ??= crypto.randomUUID()
    const { data, error } = await supabase.rpc('charwali_gluecksrad_drehen', { p_anfrage_id: anfrage.current })
    if (!error) guthabenAktualisieren()
    if (!aktiv.current) return
    if (error) {
      setMeldung('Die Buchung konnte nicht bestätigt werden. Bitte versuche es erneut.')
      setFehler(true)
      setDreht(false)
      return
    }
    anfrage.current = null
    setStatus((vorher) => ({ ...vorher, ...data, empfangen: performance.now() }))
    if (data.gewinn == null) {
      setMeldung('Dein kostenloser Dreh wurde bereits genutzt.')
      setDreht(false)
      return
    }
    const feld = status.preise.findIndex(({ token }) => token === data.gewinn)
    const ziel = (360 - feld * 360 / status.preise.length) % 360
    const ohneAnimation = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    setWinkel((vorher) => vorher + 360 * 5 + (ziel - vorher % 360 + 360) % 360)
    animation.current = setTimeout(() => {
      if (tonAn) spieleGewinnTon(audio.current)
      setMeldung(`Du hast ${data.gewinn} Token gewonnen. Der Gewinn wurde gutgeschrieben.`)
      setDreht(false)
    }, ohneAnimation ? 0 : 2400)
  }

  return (
    <section className="lobby-extra" aria-labelledby="rad-titel">
      <div className="lobby-extra-kopf">
        <h3 id="rad-titel">CHARWALI-Glücksrad</h3>
        <button type="button" onClick={schliessen} disabled={dreht}>Schließen</button>
      </div>
      <p>Ein kostenloser Dreh alle 24 Stunden. Jeder Dreh gewinnt.</p>
      {!status && !fehler && <p role="status">Glücksrad wird geladen …</p>}
      {!status && fehler && <button type="button" onClick={() => {
        setFehler(false)
        setMeldung('')
        setLadeversuch(ladeversuch + 1)
      }}>Erneut laden</button>}
      {status && <>
        <div className="gluecksrad-rahmen" aria-hidden="true">
          <div className="gluecksrad" style={{ transform: `rotate(${winkel}deg)` }}>
            {status.preise.map(({ token }, index) => <span className="gluecksrad-feld" key={token}
              style={{ '--feldwinkel': `${index * 360 / status.preise.length}deg`, '--feldfarbe': radFarben[index] }}>
              <span>{token}</span>
            </span>)}
            <span className="gluecksrad-nabe">♠</span>
          </div>
        </div>
        <div className="lobby-extra-aktionen">
          <button type="button" disabled={dreht || wartezeit > 0} onClick={drehen}>
            {dreht ? 'Das Rad dreht …' : fehler ? 'Erneut versuchen' : 'Kostenlos drehen'}
          </button>
          <label><input type="checkbox" checked={tonAn} disabled={dreht}
            onChange={(event) => setTonAn(event.target.checked)} /> Ton</label>
        </div>
        <p>Nächster kostenloser Dreh {wartezeit ? <span role="timer">{countdown}</span> : 'jetzt verfügbar'}</p>
        <h4>Gewinnwahrscheinlichkeiten</h4>
        <ul className="gluecksrad-chancen">{status.preise.map(({ token, wahrscheinlichkeit }) =>
          <li key={token}><strong>{token} Token</strong> {wahrscheinlichkeit} %</li>)}</ul>
      </>}
      <p role={fehler ? 'alert' : 'status'}>{meldung}</p>
    </section>
  )
}

export default function LobbyExtras({ guthabenAktualisieren, token }) {
  const [admin, setAdmin] = useState(false)
  const [offen, setOffen] = useState(null)

  useEffect(() => {
    let aktiv = true
    supabase.rpc('charwali_ist_administrator').then(({ data }) => {
      if (aktiv) setAdmin(data === true)
    })
    return () => { aktiv = false }
  }, [])

  return (
    <>
      <p>Dein Guthaben: {token ?? '–'} Token</p>
      <div className="lobby-extra-aktionen">
        <button type="button" onClick={() => setOffen('rad')} aria-expanded={offen === 'rad'}>Glücksrad</button>
        {admin && <button type="button" onClick={() => setOffen('admin')}
          aria-expanded={offen === 'admin'}>Administration</button>}
      </div>
      {offen === 'rad' && <Gluecksrad schliessen={() => setOffen(null)} guthabenAktualisieren={guthabenAktualisieren} />}
      {admin && offen === 'admin' && <Administration schliessen={() => setOffen(null)} />}
    </>
  )
}
