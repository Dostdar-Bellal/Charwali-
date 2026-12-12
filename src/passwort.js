export const mindestlaenge = 8

export function passwortfehler(wert) {
  if (Array.from(wert).length < mindestlaenge) return `Das Passwort muss mindestens ${mindestlaenge} Zeichen haben.`
  if (new TextEncoder().encode(wert).length > 72) return 'Das Passwort darf maximal 72 UTF-8-Bytes lang sein.'
  return ''
}
