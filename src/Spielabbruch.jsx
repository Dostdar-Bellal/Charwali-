import { useRef, useState } from 'react'

export default function Spielabbruch({ abbrechen, beschaeftigt }) {
  const dialog = useRef(null)
  const [wartet, setWartet] = useState(false)
  const [fehler, setFehler] = useState(false)

  async function bestaetigen() {
    setWartet(true)
    setFehler(false)
    try {
      if (!await abbrechen()) setFehler(true)
    } catch {
      setFehler(true)
    } finally {
      setWartet(false)
    }
  }

  return <>
    <button type="button" className="abbruch-start" aria-haspopup="dialog"
      onClick={() => { setFehler(false); dialog.current.showModal() }}>Spiel abbrechen</button>
    <dialog ref={dialog} className="spielabbruch" aria-labelledby="abbruch-frage"
      onCancel={event => { if (wartet) event.preventDefault() }}>
      <h2 id="abbruch-frage">Möchtest du das Spiel wirklich abbrechen?</h2>
      {fehler && <p role="alert">Der Abbruch wurde nicht bestätigt. Bitte versuche es erneut.</p>}
      <div>
        <button type="button" disabled={wartet} onClick={() => dialog.current.close()}>Weiter spielen</button>
        <button type="button" disabled={wartet || beschaeftigt} onClick={bestaetigen}>Ja, abbrechen</button>
      </div>
    </dialog>
  </>
}
