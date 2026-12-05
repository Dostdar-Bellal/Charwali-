export function Aufdeckausschlag({ sekunden }) {
  if (sekunden <= 0) return null
  const farbe = sekunden >= 11 ? 'gruen' : sekunden >= 6 ? 'gelb' : 'rot'
  return (
    <span className={`aufdeckuhr ${farbe}`} role="timer" aria-label={`Aufdecken: ${sekunden} Sekunden`}>
      {Array.from({ length: sekunden }, (_, index) => <i key={index} aria-hidden="true" />)}
    </span>
  )
}

export function Verwarnungen({ anzahl }) {
  if (!anzahl) return null
  return (
    <span className="aufdeckwarnungen" role="img" aria-label={`${anzahl} ${anzahl === 1 ? 'Verwarnung' : 'Verwarnungen'}`}>
      {Array.from({ length: anzahl }, (_, index) => <i key={index} aria-hidden="true" />)}
    </span>
  )
}
