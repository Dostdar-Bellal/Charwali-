import {en,Icon} from './LobbyUI.jsx'
import { useEffect, useRef, useState } from 'react'
import { supabase } from './supabaseClient.js'

const videodauer = 45
const abschnitte = 4

function wiedergegebenBis(video) {
  const { played } = video
  return played.length && played.start(0) <= 0.05 ? played.end(0) : 0
}

function Informationsvideo({ bonusVerbraucht, bonusOffen, bonusOeffnen, videoWiedergabe }) {
  const video = useRef(null)
  const [status, setStatus] = useState(null)
  const [videoabschluss, setVideoabschluss] = useState(null)
  const [fehler, setFehler] = useState(false)
  const [ladeversuch, setLadeversuch] = useState(0)

  useEffect(() => {
    const medium = video.current
    let aktiv = true
    let fortschritt = null
    let gestartet = false
    let laedt = false

    supabase.rpc('charwali_infovideo_status').then(({ data, error }) => {
      if (!aktiv) return
      if (error) {
        setFehler(true)
        return
      }
      fortschritt = data
      setStatus(data)
    })

    async function pruefen() {
      if (laedt || !fortschritt || fortschritt.abschnitt === abschnitte
          || Math.abs(medium.duration - videodauer) > 0.05 || !Number.isFinite(medium.duration)
          || (medium.paused && !medium.ended)) return

      // played enthält die tatsächlich wiedergegebenen Bereiche. Ein Sprung
      // ans Ende erzeugt keine durchgehende Wiedergabe ab Sekunde null.
      const bis = wiedergegebenBis(medium)
      const naechster = fortschritt.abschnitt + 1
      const abschnitt = gestartet ? naechster : 0
      if (abschnitt > 0 && (bis < naechster * videodauer / abschnitte - 0.03
          || (naechster === abschnitte && !medium.ended))) return

      laedt = true
      const { data, error } = await supabase.rpc('charwali_infovideo_fortschritt_45s', { p_abschnitt: abschnitt })
      laedt = false
      if (!aktiv) return
      setFehler(Boolean(error))
      if (error) return
      gestartet = true
      if (data > fortschritt.abschnitt) {
        fortschritt = { ...fortschritt, abschnitt: data }
        setStatus(fortschritt)
      }
    }

    medium.addEventListener('playing', pruefen)
    medium.addEventListener('ended', pruefen)
    const timer = setInterval(pruefen, 750)
    return () => {
      aktiv = false
      clearInterval(timer)
      medium.removeEventListener('playing', pruefen)
      medium.removeEventListener('ended', pruefen)
    }
  }, [ladeversuch])

  useEffect(() => () => videoWiedergabe?.(false), [videoWiedergabe])

  const eingeloest = bonusVerbraucht || status?.gewinn != null
  return (
    <>
      <h4>CHARWALI-Informationsvideo</h4>
      <p>Sieh das Video vollständig an und erhalte einmalig einen zusätzlichen Glücksraddreh.</p>
      <video ref={video} className="charwali-infovideo" controls playsInline preload="metadata"
        poster={import.meta.env.BASE_URL + 'charwali-infovideo-45s-poster.jpg'}
        aria-label="CHARWALI-Informationsvideo"
        onPlay={() => { setVideoabschluss(null); videoWiedergabe?.(true) }}
        onPause={() => videoWiedergabe?.(false)}
        onEnded={(event) => {
          videoWiedergabe?.(false)
          setVideoabschluss(wiedergegebenBis(event.currentTarget) >= videodauer - 0.03)
        }}
        onRateChange={(event) => {
          if (event.currentTarget.playbackRate !== 1) event.currentTarget.playbackRate = 1
        }}>
        <source src={import.meta.env.BASE_URL + 'charwali-infovideo-45s.mp4'} type="video/mp4" />
        Dein Browser kann das Video nicht abspielen.
      </video>
      <details>
        <summary>Videotext</summary>
        <ol>
          <li>Spiele weltweit mit anderen. Registriere dich kostenlos und erhalte 100 Start-Token.</li>
          <li>Wähle in der Spielehalle einen Tisch mit 5, 10, 20, 50 oder 100 Token Einsatz.</li>
          <li>Du erhältst 13 Karten. Sortiere deine Hand und spiele mit vier Spielern über vier Runden.</li>
          <li>Das Glücksrad kannst du alle zwölf Stunden kostenlos drehen.</li>
          <li>Dein Spiel. Deine Strategie. Dein Glück.</li>
        </ol>
      </details>
      {fehler && <div role="alert">
        Die Video-Belohnung konnte gerade nicht geprüft werden.
        <button type="button" onClick={() => {
          setFehler(false)
          setLadeversuch(ladeversuch + 1)
        }}>Video-Belohnung erneut prüfen</button>
      </div>}
      {!fehler && !eingeloest && status?.abschnitt !== abschnitte && videoabschluss != null &&
        <p role="status">{videoabschluss ? 'Videoabschluss wird geprüft …'
          : 'Spiele das Video von Anfang bis Ende ab, um den Bonus freizuschalten.'}</p>}
      {eingeloest ? <p role="status">Die Video-Belohnung wurde bereits eingelöst.</p>
        : status?.abschnitt === abschnitte && <button type="button" onClick={bonusOeffnen}
          aria-expanded={bonusOffen}>Zusätzlichen Dreh einlösen</button>}
    </>
  )
}

export default function KostenloseToken({ videoWiedergabe, kostenlosOeffnen, kostenlosesRad, bonusOeffnen, bonusRad, bonusVerbraucht, offen, wechseln }) {

  const video = offen==='video'||offen==='bonus'
  return <>
    <h3 className="breit" id="kostenlose-token">{en?'Free tokens':'Kostenlose Token'}</h3>
    <button onClick={kostenlosOeffnen} aria-expanded={Boolean(kostenlosesRad)}><Icon id="wheel"/>{en?'Prize wheel':'Glücksrad'}</button>
    <button onClick={()=>wechseln(offen==='ad'?null:'ad')} aria-expanded={offen==='ad'}><Icon id="ad"/>{en?'Video ad':'Werbevideo'}</button>
    {kostenlosesRad && <div className="breit">{kostenlosesRad}</div>}
    {offen==='ad' && <div className="breit">
      <p>Derzeit deaktiviert. Die Teilnahme ist freiwillig und setzt eine bestätigte Wiedergabe durch einen freigegebenen Werbeanbieter voraus.</p>
      <div className="lobby-extra-aktionen">
        <button type="button" disabled aria-describedby="werbetoken-wartezeit">Werbevideo ansehen · 10 Token</button>
        <button type="button" disabled aria-describedby="werbedreh-wartezeit">Werbevideo und Glücksrad</button>
      </div>
      <p id="werbetoken-wartezeit">10 Token nach bestätigter Wiedergabe · 15 Minuten Wartezeit</p>
      <p id="werbedreh-wartezeit">Zusätzlicher Glücksraddreh nach bestätigter Wiedergabe · 30 Minuten Wartezeit</p>

    </div>}
    <button className="breit" onClick={()=>wechseln(video?null:'video')} aria-expanded={video}><Icon id="video"/>YouTube-Video</button>
    {video && <div className="breit">
      <div className="lobby-extra-aktionen">
        <a className="charwali-youtube" href="https://youtu.be/f_xEGn9PFEQ"
          target="_blank" rel="noopener noreferrer">Video ansehen</a>
        <a className="charwali-youtube" href="https://www.youtube.com/@Bellaljan99"
          target="_blank" rel="noopener noreferrer">Kanal abonnieren</a>
      </div>
      <p>Beide Angebote sind freiwillig und unabhängig von Tokenbelohnungen.</p>
      <Informationsvideo videoWiedergabe={videoWiedergabe} bonusOeffnen={bonusOeffnen} bonusOffen={Boolean(bonusRad)} bonusVerbraucht={bonusVerbraucht} />
      {bonusRad}
    </div>}
  </>
}
