import { formen } from './kartenfarbe.js'

export function Kartenzeichen({ farbe }) {
  if (!formen.has(farbe)) return null
  return <svg className="karten-symbol" viewBox="0 0 24 24" fill="currentColor"
    aria-hidden="true" focusable="false" data-farbe={farbe}>
    <path d={formen.get(farbe)} />
  </svg>
}
