import { anzeigename } from './spielerprofil.js'
import { useState } from 'react'
import Landesflagge from './Landesflagge.jsx'
import { supabase } from './supabaseClient.js'
import './Kommunikation.css'

const smileys = [['😊', 'Lächeln'], ['😂', 'Lachen'], ['👍', 'Daumen hoch'], ['👏', 'Applaus'],
  ['❤️', 'Herz'], ['😮', 'Überraschung'], ['😢', 'Traurig']]

export default function Tischkommunikation({ tischId, benutzerId, sitze, chat, tonAktivieren }) {
  const [entwurf, setEntwurf] = useState('')
  const [meldung, setMeldung] = useState('')
  const [sendet, setSendet] = useState(false)
  const [melden, setMelden] = useState(null)

  async function senden(art, nachricht) {
    setSendet(true)
    setMeldung('')
    const { error } = await supabase.rpc('charwali_tischkommunikation_senden', {
      p_tisch: tischId, p_art: art, p_nachricht: nachricht,
    })
    setSendet(false)
    if (error) setMeldung(error.message)
    else if (art === 'chat') setEntwurf('')
  }

  async function bericht(id) {
    setSendet(true)
    const { error } = await supabase.rpc('charwali_tischkommunikation_melden', {
      p_tisch: tischId, p_nachricht: id,
    })
    setSendet(false)
    setMelden(null)
    if (!error) chat.ausblenden(id)
    setMeldung(error?.message ?? 'Die Nachricht wurde der Administration gemeldet.')
  }

  return (
    <section className="kommunikation" aria-label="Tischkommunikation">
      <div className="tischchat-schalter">
        <button type="button" className={chat.anzahlUngelesen ? 'tischchat-ungelesen' : undefined}
          aria-expanded={chat.aufgeklappt} aria-controls="charwali-tischchat" aria-label="Tischchat"
          aria-describedby={chat.anzahlUngelesen ? 'tischchat-ungelesen' : undefined}
          onClick={() => {
            if (!chat.aufgeklappt && chat.tonAn) tonAktivieren()
            chat.chatUmschalten()
          }}>
          Tischchat
        </button>
        <span className="tischchat-zaehleransage" role="status" id="tischchat-ungelesen">
          {chat.anzahlUngelesen ? `${chat.anzahlUngelesen} ungelesene Chatnachrichten und Smileys` : ''}
        </span>
        {chat.anzahlUngelesen > 0 && <span className="tischchat-zaehler" aria-hidden="true">{chat.anzahlUngelesen}</span>}
      </div>
      {chat.offen && <div className="kommunikation-aktionen" aria-label="Smileys">
        {smileys.map(([symbol, name]) => <button key={symbol} type="button" aria-label={name}
          disabled={sendet} onClick={() => senden('smiley', symbol)}>{symbol}</button>)}
      </div>}
      <p role="status">{meldung}</p>
      <div id="charwali-tischchat" hidden={!chat.aufgeklappt}>
        <label><input type="checkbox" checked={chat.tonAn} onChange={(event) => {
          if (event.target.checked) tonAktivieren()
          chat.setTonAn(event.target.checked)
        }} /> Benachrichtigungston</label>
        {(!chat.pause || chat.offen === false) && <p>Chat und Smileys sind zwischen den Händen verfügbar.</p>}
        {chat.fehler && chat.pause && <p role="alert">Der Tischchat konnte nicht geladen werden.</p>}
        {chat.offen && <>
          <ul className="kommunikation-verlauf" aria-label="Nachrichten">
            {chat.nachrichten.map((n) => <li key={n.id}>
              <bdi>{anzeigename(n.spieler_name)}</bdi> <Landesflagge code={n.land_code} />
              {n.art === 'smiley' ? <p className="tischchat-smiley"><span>Smiley</span> {n.nachricht}</p>
                : <p dir="auto">{n.nachricht}</p>}
              {n.spieler_id !== benutzerId && (melden === n.id
                ? <div className="kommunikation-aktionen">
                  <button type="button" disabled={sendet} onClick={() => bericht(n.id)}>Meldung senden</button>
                  <button type="button" onClick={() => setMelden(null)}>Abbrechen</button>
                </div>
                : <button type="button" onClick={() => setMelden(n.id)}>Melden</button>)}
            </li>)}
          </ul>
          <form onSubmit={(event) => { event.preventDefault(); senden('chat', entwurf) }}>
            <label htmlFor="tischchat-nachricht">Nachricht</label>
            <input id="tischchat-nachricht" dir="auto" maxLength={280} required value={entwurf}
              onChange={(event) => setEntwurf(event.target.value)} />
            <button type="submit" disabled={sendet || !entwurf.trim()}>Senden</button>
          </form>
        </>}
        <div className="kommunikation-aktionen">
          {sitze.filter((s) => s.spieler_id && s.spieler_id !== benutzerId).map((s) =>
            <button key={s.spieler_id} type="button" onClick={() => chat.stummschalten(s.spieler_id)}>
              <bdi>{anzeigename(s.spieler_name)}</bdi> {chat.stummeSpieler.includes(s.spieler_id) ? 'wieder anzeigen' : 'stummschalten'}
            </button>
          )}
        </div>
      </div>
    </section>
  )
}
