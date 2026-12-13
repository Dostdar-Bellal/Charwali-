// Anzeige unabhängig von der Schrift und dem übertragenen Symbol.
// Die Karte selbst bleibt für Spielregeln und Serveraktionen unverändert.
export const formen = new Map([
  ['Pik', 'M12 1C9 5 1 9 1 15C1 20 7 22 11 17Q11 20 8 23H16Q13 20 13 17C17 22 23 20 23 15C23 9 15 5 12 1Z'],
  ['Herz', 'M12 22C8 18 1 13 1 7.8C1 1 9 0 12 6C15 0 23 1 23 7.8C23 13 16 18 12 22Z'],
  ['Karo', 'M12 0.5L21.5 12 12 23.5 2.5 12Z'],
  ['Kreuz', 'M9 10A5 5 0 1 1 15 10C21 7 26 15 21 19C18 21 15 20 13 17Q13 20 16 23H8Q11 20 11 17C9 20 6 21 3 19C-2 15 3 7 9 10Z'],
])
const symbole = new Map([['♠','Pik'], ['♥','Herz'], ['♦','Karo'], ['♣','Kreuz']])

export function kartenfarbe(karte) {
  if (formen.has(karte.farbe)) return karte.farbe
  const ausId = String(karte.id).split('-')[0]
  return formen.has(ausId) ? ausId : symbole.get(karte.symbol?.[0])
}
