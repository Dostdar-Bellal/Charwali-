import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'

const leereAnzeige = {
  partner: '', medienart: 'bild', medien_url: '', ziel_url: '',
  beginn: '', ende: '', aktiv: false,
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

export function AnzeigenVerwaltung({ nachSpeichern }) {
  const [anzeigen, setAnzeigen] = useState([])
  const [entwurf, setEntwurf] = useState(leereAnzeige)
  const [laedt, setLaedt] = useState(true)
  const [speichert, setSpeichert] = useState(false)
  const [meldung, setMeldung] = useState(null)

  useEffect(() => {
    let aktiv = true
    supabase.from('charwali_anzeigen').select().order('beginn', { ascending: false }).then(({ data, error }) => {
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
        ...felder,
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
    const tabelle = supabase.from('charwali_anzeigen')
    const anfrage = id ? tabelle.update(werte).eq('id', id) : tabelle.insert(werte)
    const { data, error } = await anfrage.select().single()
    setSpeichert(false)
    if (error) {
      setMeldung({ fehler: true, text: 'Die Anzeige konnte nicht gespeichert werden.' })
      return
    }
    setAnzeigen((alt) => [data, ...alt.filter((anzeige) => anzeige.id !== data.id)]
      .sort((a, b) => Date.parse(b.beginn) - Date.parse(a.beginn)))
    setEntwurf(leereAnzeige)
    setMeldung({ fehler: false, text: 'Anzeige gespeichert.' })
    nachSpeichern()
  }

  return (
    <details className="anzeigen-verwaltung">
      <summary>Bezahlte Werbepartner verwalten</summary>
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
              {anzeigen.map(({ id, partner, aktiv, beginn }) =>
                <option key={id} value={id}>{partner} · {lokaleZeit(beginn)} · {aktiv ? 'aktiviert' : 'deaktiviert'}</option>)}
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
          <label className="anzeigen-aktiv">
            <input type="checkbox" checked={entwurf.aktiv}
              onChange={(event) => setEntwurf({ ...entwurf, aktiv: event.target.checked })} />
            Anzeige aktivieren
          </label>
          <button type="submit">{speichert ? 'Speichert …' : 'Anzeige speichern'}</button>
        </fieldset>
      </form>
      {meldung && <p role={meldung.fehler ? 'alert' : 'status'}>{meldung.text}</p>}
    </details>
  )
}

export default function LobbyAnzeigen({ version, videoWiedergabe }) {
  const [anzeigen, setAnzeigen] = useState([])
  const [spielendesVideo, setSpielendesVideo] = useState(null)

  useEffect(() => {
    let aktiv = true
    let ablauf
    let anfrage = 0

    async function laden() {
      const nr = ++anfrage
      const { data, error } = await supabase.from('charwali_lobby_anzeigen').select().order('beginn')
      if (!aktiv || nr !== anfrage) return
      clearTimeout(ablauf)
      const gueltige = error ? [] : data
      setAnzeigen(gueltige)
      // Die Liste kommt vom Server. Den nächsten Wechsel zeitnah neu abfragen.
      const ende = Math.min(...gueltige.map((anzeige) => Date.parse(anzeige.ende)))
      const rest = ende - Date.now()
      if (rest > 0 && rest < 30000) ablauf = setTimeout(laden, rest + 100)
    }

    laden()
    const timer = setInterval(laden, 30000)
    window.addEventListener('focus', laden)
    return () => {
      aktiv = false
      clearInterval(timer)
      clearTimeout(ablauf)
      window.removeEventListener('focus', laden)
    }
  }, [version])

  const videoAktiv = anzeigen.some(({ id }) => id === spielendesVideo)
  useEffect(() => {
    if (!videoAktiv) return
    videoWiedergabe(true)
    return () => videoWiedergabe(false)
  }, [videoAktiv, videoWiedergabe])

  if (!anzeigen.length) return null
  return (
    <section className="lobby-extra lobby-anzeigen" aria-label="Bezahlte Anzeigen">
      {anzeigen.map(({ id, partner, medienart, medien_url, ziel_url }) => (
        <article key={id}>
          <p>Anzeige</p>
          <h3>{partner}</h3>
          {medienart === 'video'
            ? <video src={medien_url} controls playsInline preload="none" aria-label={'Anzeige von ' + partner}
              onPlay={(event) => {
                for (const video of event.currentTarget.closest('.lobby-anzeigen').querySelectorAll('video')) {
                  if (video !== event.currentTarget) video.pause()
                }
                setSpielendesVideo(id)
              }}
              onPause={() => setSpielendesVideo((aktuell) => aktuell === id ? null : aktuell)} />
            : <img src={medien_url} loading="lazy" referrerPolicy="no-referrer" alt={'Anzeige von ' + partner} />}
          {ziel_url && <a href={ziel_url} target="_blank" rel="noopener noreferrer">Mehr über {partner}</a>}
        </article>
      ))}
    </section>
  )
}
