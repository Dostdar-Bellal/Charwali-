import { useRef, useState } from 'react'
import './Profilbild.css'

const kategorien = ['Männer', 'Frauen', 'Cartoons', 'Royal & elegant']
const motive = [
  'Minzgrüner Hoodie', 'Dunkler Bart', 'Runde Brille', 'Silberbart', 'Schnurrbart',
  'Kupferlocken', 'Goldene Brille', 'Kopfhörer', 'Silberhaar', 'Haarknoten',
  'Goldene Creolen', 'Rote Brille', 'Schwarzer Bob', 'Türkiser Sari', 'Violettes Kopftuch',
  'Rote Wellen', 'Silberne Zöpfe', 'Blonder Kurzhaarschnitt', 'Pferdeschwanz', 'Jade-Haarnadel',
  'Katze mit Sonnenbrille', 'Frosch mit Fliege', 'Panda', 'Lama mit Schal', 'Fuchs',
  'Otter im Regenmantel', 'Papagei', 'Oktopus', 'Eule', 'Bulldogge',
  'Smaragdkönigin', 'Rubinkönig', 'Kaiserin', 'Prinz', 'Saphirkönigin',
  'Maharadscha', 'Herzogin', 'Gentleman', 'Gräfin', 'König in Blau',
]
const pfad = index => '/avatare/serie/' + String(index + 1).padStart(2, '0') + '.webp'
const mensch = '/avatare/02.jpg'
const roboter = '/avatare/08.jpg'

// Früher gewählte Avatare sind JPEGs ohne Motiv-ID. Nur die Anzeige
// des alten Robotermotivs ersetzen, unabhängig vom JPEG-Encoder.
function farbprobe(bild) {
  const canvas = document.createElement('canvas')
  canvas.width = canvas.height = 16
  const ctx = canvas.getContext('2d')
  ctx.drawImage(bild, 0, 0, 16, 16)
  return ctx.getImageData(0, 0, 16, 16).data
}

let vorlage
async function alterRoboter(bild) {
  if (bild.naturalWidth !== 192 || bild.naturalHeight !== 192) return false
  const probe = farbprobe(bild)
  if (!vorlage) {
    const original = new Image()
    original.src = roboter
    vorlage = original.decode().then(() => farbprobe(original))
  }
  const referenz = await vorlage
  const differenz = probe.reduce((summe, kanal, i) => summe + Math.abs(kanal - referenz[i]), 0)
  return differenz < 8 * 16 * 16 * 3
}

export function Profilbild({ foto, eigenes = false, klein = false, computer = false }) {
  const [defekt, setDefekt] = useState(null)
  const vorhanden = !computer && foto && foto !== roboter && foto !== defekt
  const standard = computer ? roboter : mensch
  const alt = vorhanden ? (eigenes ? 'Mein Profilfoto' : '') : computer ? 'Computerspieler' : 'Standard-Profilbild'
  return <img className={'profil-bild' + (klein ? ' mini' : eigenes ? ' gross' : '')}
    src={vorhanden ? foto : standard} alt={alt} draggable={false}
    onLoad={event => {
      if (vorhanden && foto.startsWith('data:image/jpeg;')) {
        alterRoboter(event.currentTarget).then(treffer => {
          if (treffer) setDefekt(foto)
        }).catch(() => { /* Bei einem Lesefehler das Originalfoto beibehalten. */ })
      }
    }}
    onError={() => setDefekt(foto)} onContextMenu={event => event.preventDefault()} />
}

async function fotoLesen(datei) {
  if (!datei.type.startsWith('image/') || datei.size > 10 * 1024 * 1024) {
    throw new Error('Bitte wähle ein Bild mit höchstens 10 MB.')
  }
  const bild = await createImageBitmap(datei)
  const canvas = document.createElement('canvas')
  const seite = Math.min(bild.width, bild.height)
  canvas.width = canvas.height = Math.min(256, seite)
  try {
    canvas.getContext('2d').drawImage(bild, (bild.width - seite) / 2,
      (bild.height - seite) / 2, seite, seite, 0, 0, canvas.width, canvas.height)
  } finally {
    bild.close()
  }
  for (const qualitaet of [0.85, 0.7, 0.5]) {
    const jpeg = canvas.toDataURL('image/jpeg', qualitaet)
    if (jpeg.length <= 100000 && jpeg.startsWith('data:image/jpeg;base64,')) return jpeg
  }
  throw new Error('Das Foto lässt sich nicht verkleinern.')
}

export function Bildauswahl({ foto, gesperrt, speichern, amTisch = false }) {
  const dialog = useRef(null)
  const eingabe = useRef(null)
  const [gruppe, setGruppe] = useState(0)
  const [offen, setOffen] = useState(false)
  const [auswahl, setAuswahl] = useState(undefined)
  const [wartet, setWartet] = useState(false)
  const [fehler, setFehler] = useState('')
  const vorschau = auswahl === undefined ? foto : auswahl

  async function hochladen(event) {
    const datei = event.target.files[0]
    event.target.value = ''
    if (!datei) return
    setWartet(true)
    setFehler('')
    setAuswahl(undefined)
    try {
      setAuswahl(await fotoLesen(datei))
    } catch (error) {
      setFehler(error.name === 'Error' ? error.message : 'Dieses Bild lässt sich nicht öffnen. Bitte wähle ein anderes.')
    } finally {
      setWartet(false)
    }
  }

  async function bestaetigen() {
    setWartet(true)
    setFehler('')
    try {
      let wert = auswahl
      if (motive.some((_, i) => pfad(i) === auswahl)) {
        const antwort = await fetch(auswahl)
        if (!antwort.ok) throw new Error('Avatar konnte nicht geladen werden.')
        wert = await fotoLesen(await antwort.blob())
      }
      await speichern(wert)
      dialog.current?.close()
    } catch (error) {
      setFehler('Speichern fehlgeschlagen. ' + error.message)
    } finally {
      setWartet(false)
    }
  }

  return <>
    <button type="button" className={amTisch ? 'bild-am-tisch' : undefined}
      aria-label="Profilbild ändern" aria-haspopup="dialog" disabled={gesperrt}
      onClick={() => {
        setAuswahl(undefined)
        setFehler('')
        setGruppe(0)
        setOffen(true)
        dialog.current.showModal()
      }}>
      {amTisch ? <Profilbild foto={foto} /> : 'Profilbild ändern'}
    </button>
    <dialog ref={dialog} className="bildauswahl" aria-label="Profilbild wählen"
      onClose={() => { setOffen(false); setAuswahl(undefined) }}
      onCancel={event => { if (wartet) event.preventDefault() }}>
      {offen && <>
        <h2>Profilbild wählen</h2>
        <Profilbild foto={vorschau} eigenes />
        <div className="bildgruppen" role="group" aria-label="Avatar-Kategorien">
          {kategorien.map((titel, index) => <button key={titel} type="button"
            aria-pressed={gruppe === index} onClick={() => setGruppe(index)}>{titel}</button>)}
        </div>
        <div className="bildraster" role="group" aria-label={kategorien[gruppe]}>
          {motive.map((name, i) => Math.floor(i / 10) === gruppe && <button key={name} type="button" disabled={wartet}
            aria-label={name} aria-pressed={auswahl === pfad(i)}
            onClick={() => { setAuswahl(pfad(i)); setFehler('') }}>
            <img loading="lazy" src={pfad(i)} alt="" />
          </button>)}
        </div>
        <input ref={eingabe} type="file" accept="image/*" hidden onChange={hochladen} />
        <button type="button" disabled={wartet} onClick={() => eingabe.current.click()}>Eigenes Foto wählen</button>
        {foto && <button type="button" className="bild-link" disabled={wartet}
          onClick={() => { setAuswahl(null); setFehler('') }}>Profilfoto entfernen</button>}
        {foto && auswahl !== undefined && <p>Beim Speichern wird dein bisheriges Bild {auswahl ? 'ersetzt' : 'entfernt'}.</p>}
        {fehler && <p role="alert">{fehler}</p>}
        <div className="bildaktionen">
          <button type="button" className="bild-link" disabled={wartet} onClick={() => dialog.current.close()}>Abbrechen</button>
          <button type="button" disabled={wartet || gesperrt || auswahl === undefined}
            onClick={bestaetigen}>Speichern</button>
        </div>
      </>}
    </dialog>
  </>
}
