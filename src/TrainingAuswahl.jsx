import { useState } from 'react'

export function Trainingslimit({ rest }) {
  if (rest == null) return null
  return (
    <p className="trainingslimit">
      {rest === 0
        ? '10 von 10 Token in den letzten 24 Stunden gewonnen. Du kannst ohne Belohnung unbegrenzt weiterspielen.'
        : `Noch ${rest} von 10 Trainingstoken im gleitenden 24-Stunden-Zeitraum gewinnbar.`}
    </p>
  )
}

export default function TrainingAuswahl({ rest, starten, beitreten, beschaeftigt, fehler }) {
  const [offen, setOffen] = useState(false)
  const [code, setCode] = useState('')
  return (
    <section className="trainingsauswahl" aria-label="Computerspiel – Training">
      <button type="button" className="training-start" aria-expanded={offen}
        onClick={() => setOffen(!offen)}>
        Computerspiel – Training
      </button>
      {offen && (
        <div className="trainingsoptionen">
          <p>0 Token Einsatz · Keine Verluste oder Gebühren · 1 Token pro Packgewinn, 4 für einen Vierling</p>
          <Trainingslimit rest={rest} />
          {[1, 2, 3].map((anzahl) => (
            <button type="button" key={anzahl} disabled={beschaeftigt} onClick={() => starten(anzahl)}>
              {anzahl === 1 ? '1 echter Spieler' : `${anzahl} echte Spieler`} und {4 - anzahl === 1
                ? '1 Computerspieler' : `${4 - anzahl} Computerspieler`}
            </button>
          ))}
          <form onSubmit={(event) => {
            event.preventDefault()
            beitreten(code.trim())
          }}>
            <label>
              Einladungscode
              <input value={code} onChange={(event) => setCode(event.target.value)} required />
            </label>
            <button disabled={beschaeftigt} type="submit">Training beitreten</button>
          </form>
          {fehler && <p role="alert">{fehler}</p>}
        </div>
      )}
    </section>
  )
}
