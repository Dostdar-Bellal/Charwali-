import { useEffect, useRef, useState } from 'react'
import musikUrl from './assets/lobbymusik.mp3'

function einstellungLesen(schluessel) {
  try {
    const daten = JSON.parse(localStorage.getItem(schluessel))
    if (typeof daten?.aktiv === 'boolean' && Number.isFinite(daten.lautstaerke)) {
      return { aktiv: daten.aktiv, lautstaerke: Math.min(1, Math.max(0, daten.lautstaerke)) }
    }
  } catch {
    // Die Entscheidung gilt auch ohne Browserspeicher für diese Sitzung.
  }
  return { aktiv: null, lautstaerke: 0.35 }
}

export default function LobbyMusik({ benutzerId, sichtbar, videoLaeuft }) {
  const schluessel = `charwali-lobbymusik:${benutzerId}`
  const [einstellung, setEinstellung] = useState(() => einstellungLesen(schluessel))
  const [tabSichtbar, setTabSichtbar] = useState(() => !document.hidden)
  const [spielt, setSpielt] = useState(false)
  const [fehler, setFehler] = useState('')
  const ton = useRef(null)
  const volume = useRef(einstellung.lautstaerke)

  function tonFreigeben() {
    const Audio = window.AudioContext || window.webkitAudioContext
    if (!Audio) return null
    if (!ton.current) {
      const kontext = new Audio()
      const regler = kontext.createGain()
      regler.gain.value = volume.current
      regler.connect(kontext.destination)
      ton.current = { kontext, regler, position: 0, datei: null }
    }
    void ton.current.kontext.resume().catch(() => {})
    return ton.current
  }

  useEffect(() => {
    const wechseln = () => setTabSichtbar(!document.hidden)
    const speichernImAnderenTab = (event) => {
      if (event.key === schluessel) setEinstellung(einstellungLesen(schluessel))
    }
    document.addEventListener('visibilitychange', wechseln)
    window.addEventListener('storage', speichernImAnderenTab)
    return () => {
      document.removeEventListener('visibilitychange', wechseln)
      window.removeEventListener('storage', speichernImAnderenTab)
    }
  }, [schluessel])

  useEffect(() => () => {
    const verwendeterTon = ton.current
    ton.current = null
    if (verwendeterTon) void verwendeterTon.kontext.close().catch(() => {})
  }, [])

  useEffect(() => {
    volume.current = einstellung.lautstaerke
    const regler = ton.current?.regler
    if (regler) regler.gain.setValueAtTime(einstellung.lautstaerke, ton.current.kontext.currentTime)
    if (einstellung.aktiv !== null) {
      try { localStorage.setItem(schluessel, JSON.stringify(einstellung)) } catch { /* optional */ }
    }
  }, [einstellung, schluessel])

  const darfSpielen = einstellung.aktiv === true && sichtbar && !videoLaeuft && tabSichtbar
  useEffect(() => {
    if (!darfSpielen) return
    const audio = tonFreigeben()
    if (!audio) return

    const { kontext, regler } = audio
    const abbrechen = new AbortController()
    let quelle
    let gestartet
    let sperreFreigeben
    const halten = new Promise((resolve) => { sperreFreigeben = resolve })
    async function starten() {
      if (abbrechen.signal.aborted) return
      audio.datei ??= fetch(musikUrl).then((antwort) => {
        if (!antwort.ok) throw new Error('Musikdatei fehlt.')
        return antwort.arrayBuffer()
      }).then((daten) => kontext.decodeAudioData(daten)).catch((error) => {
        audio.datei = null
        throw error
      })
      const datei = await Promise.race([audio.datei, halten])
      if (abbrechen.signal.aborted) return
      await Promise.race([kontext.resume(), halten])
      if (abbrechen.signal.aborted) return
      quelle = kontext.createBufferSource()
      quelle.buffer = datei
      quelle.loop = true
      quelle.connect(regler)
      gestartet = kontext.currentTime
      quelle.start(0, audio.position)
      setSpielt(true)
      await halten
    }

    const aufgabe = navigator.locks?.request('charwali-lobbymusik', { signal: abbrechen.signal }, starten) ?? starten()
    void aufgabe.catch(() => {
      if (!abbrechen.signal.aborted) setFehler('Die Hintergrundmusik konnte nicht geladen werden.')
    })

    return () => {
      abbrechen.abort()
      if (quelle) {
        audio.position = (audio.position + kontext.currentTime - gestartet) % quelle.buffer.duration
        quelle.stop()
        quelle.disconnect()
      }
      sperreFreigeben()
      setSpielt(false)
    }
  }, [darfSpielen])

  function entscheiden(aktiv) {
    if (aktiv) tonFreigeben()
    setEinstellung((wert) => ({ ...wert, aktiv }))
  }

  if (!sichtbar) return null
  return (
    <section className="lobbymusik" aria-label="Hintergrundmusik">
      {einstellung.aktiv === null ? (
        <>
          <p>Möchtest du die Hintergrundmusik aktivieren?</p>
          <button type="button" onClick={() => entscheiden(true)}>Ja, aktivieren</button>
          <button type="button" onClick={() => entscheiden(false)}>Nein, danke</button>
        </>
      ) : (
        <>
          <button type="button" aria-pressed={einstellung.aktiv} onClick={() => entscheiden(!einstellung.aktiv)}>
            {einstellung.aktiv ? 'Hintergrundmusik ausschalten' : 'Hintergrundmusik einschalten'}
          </button>
          <label>Lautstärke der Hintergrundmusik
            <input type="range" min="0" max="1" step="0.05" value={einstellung.lautstaerke}
              onChange={(event) => {
                const lautstaerke = Number(event.target.value)
                setEinstellung((wert) => ({ ...wert, lautstaerke }))
              }} />
          </label>
          {darfSpielen && !spielt && !fehler && (
            <button type="button" onClick={tonFreigeben}>Hintergrundmusik starten</button>
          )}
          {fehler && <p role="status">{fehler}</p>}
        </>
      )}
    </section>
  )
}
