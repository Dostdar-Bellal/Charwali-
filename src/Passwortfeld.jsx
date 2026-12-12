import { useState } from 'react'
import './Passwortfeld.css'

export function Passwortfeld({ bezeichnung = 'Passwort', ...props }) {
  const [sichtbar, setSichtbar] = useState(false)
  const aktion = bezeichnung + (sichtbar ? ' verbergen' : ' anzeigen')
  return <span className="passwortfeld">
    <input {...props} type={sichtbar ? 'text' : 'password'} />
    <button type="button" className="passwortauge" title={aktion} aria-label={aktion}
      onClick={() => setSichtbar(v => !v)}>
      <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor"
        strokeWidth="1.8" strokeLinecap="round" aria-hidden="true">
        <path d="M2 12Q12 -4 22 12Q12 28 2 12Z" /><circle cx="12" cy="12" r="3" />
        {sichtbar && <path d="M3 3L21 21" />}
      </svg>
    </button>
  </span>
}
