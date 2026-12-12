import { anzeigename } from './spielerprofil.js'
import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'
import './Kommunikation.css'

const kategorien = {
  lob: 'Lob', kritik: 'Kritik', vorschlag: 'Verbesserungsvorschlag', technik: 'Technisches Problem', meldung: 'Chatmeldung',
}
const statusnamen = { offen: 'Offen', in_bearbeitung: 'In Bearbeitung', erledigt: 'Erledigt' }
const datum = new Intl.DateTimeFormat('de-DE', { dateStyle: 'medium', timeStyle: 'short' })

export function LobbyFeedback() {
  const [kategorie, setKategorie] = useState('lob')
  const [nachricht, setNachricht] = useState('')
  const [sendet, setSendet] = useState(false)
  const [meldung, setMeldung] = useState('')

  async function senden(event) {
    event.preventDefault()
    setSendet(true)
    setMeldung('')
    const { error } = await supabase.rpc('charwali_feedback_senden', {
      p_kategorie: kategorie, p_nachricht: nachricht,
    })
    setSendet(false)
    if (!error) setNachricht('')
    setMeldung(error?.message ?? 'Deine Nachricht wurde an die Administration gesendet.')
  }

  return <section className="lobby-extra kommunikation" aria-labelledby="feedback-titel">
    <h3 id="feedback-titel">Lob, Kritik und Vorschläge</h3>
    <p>Deine Nachricht ist nur für die Administration sichtbar.</p>
    <form onSubmit={senden}>
      <label>Kategorie
        <select value={kategorie} onChange={(event) => setKategorie(event.target.value)}>
          {Object.entries(kategorien).filter(([id]) => id !== 'meldung')
            .map(([id, name]) => <option key={id} value={id}>{name}</option>)}
        </select>
      </label>
      <label>Nachricht
        <textarea dir="auto" required maxLength={2000} value={nachricht}
          onChange={(event) => setNachricht(event.target.value)} />
      </label>
      <button type="submit" disabled={sendet || !nachricht.trim()}>Nachricht senden</button>
    </form>
    <p role="status">{meldung}</p>
  </section>
}

export function FeedbackAdministration() {
  const [seiten, setSeiten] = useState([null])
  const [ansicht, setAnsicht] = useState(null)
  const [version, setVersion] = useState(0)
  const [meldung, setMeldung] = useState('')
  const [speichert, setSpeichert] = useState(false)
  const vor = seiten.at(-1)

  useEffect(() => {
    let aktiv = true
    supabase.rpc('charwali_feedback_admin', { p_vor_id: vor }).then(({ data, error }) => {
      if (aktiv) setAnsicht({ vor, data, error })
    })
    return () => { aktiv = false }
  }, [vor, version])

  const { data, error } = ansicht?.vor === vor ? ansicht : {}
  async function statusSpeichern(id, status) {
    setSpeichert(true)
    const { error: fehler } = await supabase.rpc('charwali_feedback_status', { p_id: id, p_status: status })
    setSpeichert(false)
    setMeldung(fehler?.message ?? 'Status gespeichert.')
    if (!fehler) {
      setAnsicht((alt) => alt?.vor === vor && alt.data
        ? { ...alt, data: alt.data.map((n) => n.id === id ? { ...n, status } : n) }
        : alt)
    }
  }

  return <section className="lobby-extra kommunikation" aria-labelledby="feedback-admin-titel">
    <h3 id="feedback-admin-titel">Rückmeldungen und Chatmeldungen</h3>
    <button type="button" onClick={() => { setSeiten([null]); setVersion(version + 1) }}>Aktualisieren</button>
    {error && <p role="alert">Rückmeldungen konnten nicht geladen werden.</p>}
    {data?.length === 0 && <p>Auf dieser Seite gibt es keine Rückmeldungen.</p>}
    {data?.length > 0 && <div className="lobby-extra-tabelle" tabIndex={0} role="region" aria-label="Rückmeldungen">
      <table>
        <thead><tr>{['Datum', 'Spielername', 'Kategorie', 'Nachricht', 'Bearbeitungsstatus']
          .map((name) => <th key={name} scope="col">{name}</th>)}</tr></thead>
        <tbody>{data.map((n) => <tr key={n.id}>
          <td>{datum.format(Date.parse(n.erstellt_am))}</td>
          <td><bdi>{anzeigename(n.spieler_name)}</bdi></td><td>{kategorien[n.kategorie]}</td><td dir="auto">{n.nachricht}</td>
          <td><select aria-label={`Bearbeitungsstatus für Rückmeldung ${n.id}`}
            disabled={speichert} value={n.status} onChange={(event) => statusSpeichern(n.id, event.target.value)}>
            {Object.entries(statusnamen).map(([id, name]) => <option key={id} value={id}>{name}</option>)}
          </select></td>
        </tr>)}</tbody>
      </table>
    </div>}
    {(seiten.length > 1 || data?.length === 25) && <div className="kommunikation-aktionen">
      <button type="button" disabled={seiten.length === 1} onClick={() => setSeiten(seiten.slice(0, -1))}>Zurück</button>
      <button type="button" disabled={data?.length !== 25} onClick={() => setSeiten([...seiten, data.at(-1).id])}>Weiter</button>
    </div>}
    <p role="status">{meldung}</p>
  </section>
}
