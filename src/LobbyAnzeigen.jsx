import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'

const leereAnzeige = {
  partner: '', medienart: 'bild', medien_url: '', ziel_url: '',
  beginn: '', ende: '',
}

function lokaleZeit(wert) {
  const datum = new Date(wert)
  return new Date(datum.getTime() - datum.getTimezoneOffset() * 60000).toISOString().slice(0, 16)
}

function httpsUrl(wert) {
  const url = new URL(wert)
  if (url.protocol !== 'https:' || !url.hostname || url.username || url.password) throw new Error()
  return url.href
}

export function AnzeigenVerwaltung() {
  const [anzeigen, setAnzeigen] = useState([])
  const [entwurf, setEntwurf] = useState(leereAnzeige)
  const [laedt, setLaedt] = useState(true)
  const [speichert, setSpeichert] = useState(false)
  const [meldung, setMeldung] = useState(null)

  useEffect(() => {
    let aktiv = true
    supabase.rpc('charwali_anzeigen_admin').then(({ data, error }) => {
      if (!aktiv) return
      setLaedt(false)
      if (error) setMeldung({ fehler: true, text: 'Anzeigen konnten nicht geladen werden.' })
      else setAnzeigen(data)
    })
    return () => { aktiv = false }
  }, [])

  async function speichern(event) {
    event.preventDefault()
    const { id, ...felder } = entwurf
    let werte
    try {
      werte = {
        partner: felder.partner.trim(),
        medien_url: httpsUrl(felder.medien_url.trim()),
        ziel_url: felder.ziel_url.trim() ? httpsUrl(felder.ziel_url.trim()) : null,
        beginn: new Date(felder.beginn).toISOString(),
        ende: new Date(felder.ende).toISOString(),
      }
      if (!werte.partner || werte.ende <= werte.beginn) throw new Error()
    } catch {
      setMeldung({ fehler: true, text: 'Gib einen Partnernamen und gültige HTTPS-Adressen an. Das Ende muss nach dem Beginn liegen.' })
      return
    }

    setSpeichert(true)
    setMeldung(null)
    const { data, error } = await supabase.rpc('charwali_anzeigen_entwurf_speichern', {
      p_id: id ?? null,
      p_partner: werte.partner,
      p_medienart: felder.medienart,
      p_medien_url: werte.medien_url,
      p_ziel_url: werte.ziel_url,
      p_beginn: werte.beginn,
      p_ende: werte.ende,
    }).single()
    setSpeichert(false)
    if (error) {
      setMeldung({ fehler: true, text: 'Die Anzeige konnte nicht gespeichert werden.' })
      return
    }
    setAnzeigen((alt) => [data, ...alt.filter((anzeige) => anzeige.id !== data.id)]
      .sort((a, b) => Date.parse(b.beginn) - Date.parse(a.beginn)))
    setEntwurf(leereAnzeige)
    setMeldung({ fehler: false, text: 'Anzeigenentwurf gespeichert.' })
  }

  return (
    <details className="anzeigen-verwaltung">
      <summary>Anzeigenentwürfe verwalten</summary>
      <p>Kommerzielle Anzeigen sind deaktiviert.</p>
      {laedt && <p role="status">Anzeigen werden geladen …</p>}
      <form onSubmit={speichern}>
        <fieldset disabled={laedt || speichert}>
          <label>Kampagne
            <select value={entwurf.id ?? ''} onChange={(event) => {
              const anzeige = anzeigen.find(({ id }) => id === event.target.value)
              setEntwurf(anzeige ? { ...anzeige, ziel_url: anzeige.ziel_url ?? '',
                beginn: lokaleZeit(anzeige.beginn), ende: lokaleZeit(anzeige.ende) } : leereAnzeige)
              setMeldung(null)
            }}>
              <option value="">Neue Anzeige</option>
              {anzeigen.map(({ id, partner, beginn }) =>
                <option key={id} value={id}>{partner} · {lokaleZeit(beginn)}</option>)}
            </select>
          </label>
          <label>Name des Werbepartners
            <input required maxLength={120} value={entwurf.partner}
              onChange={(event) => setEntwurf({ ...entwurf, partner: event.target.value })} />
          </label>
          <label>Medienart
            <select value={entwurf.medienart}
              onChange={(event) => setEntwurf({ ...entwurf, medienart: event.target.value })}>
              <option value="bild">Bild</option>
              <option value="video">Video</option>
            </select>
          </label>
          <label>HTTPS-Adresse der Medien-Datei
            <input required type="url" maxLength={2048} value={entwurf.medien_url}
              onChange={(event) => setEntwurf({ ...entwurf, medien_url: event.target.value })} />
          </label>
          <label>YouTube-Kanal oder Internetseite (freiwillig)
            <input type="url" maxLength={2048} value={entwurf.ziel_url}
              onChange={(event) => setEntwurf({ ...entwurf, ziel_url: event.target.value })} />
          </label>
          <p>Zeitzone dieses Geräts ({Intl.DateTimeFormat().resolvedOptions().timeZone})</p>
          <label>Beginn der Werbelaufzeit
            <input required type="datetime-local" value={entwurf.beginn}
              onChange={(event) => setEntwurf({ ...entwurf, beginn: event.target.value })} />
          </label>
          <label>Ende der Werbelaufzeit
            <input required type="datetime-local" value={entwurf.ende}
              onChange={(event) => setEntwurf({ ...entwurf, ende: event.target.value })} />
          </label>
          <button type="submit">{speichert ? 'Speichert …' : 'Entwurf speichern'}</button>
        </fieldset>
      </form>
      {meldung && <p role={meldung.fehler ? 'alert' : 'status'}>{meldung.text}</p>}
    </details>
  )
}
