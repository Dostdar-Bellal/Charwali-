const farben = [
  { symbol: '♠', name: 'Pik', rot: false },
  { symbol: '♥', name: 'Herz', rot: true },
  { symbol: '♦', name: 'Karo', rot: true },
  { symbol: '♣', name: 'Kreuz', rot: false },
]

export const werte = [
  { name: '2', rang: 2 },
  { name: '3', rang: 3 },
  { name: '4', rang: 4 },
  { name: '5', rang: 5 },
  { name: '6', rang: 6 },
  { name: '7', rang: 7 },
  { name: '8', rang: 8 },
  { name: '9', rang: 9 },
  { name: '10', rang: 10 },
  { name: 'B', rang: 11 },
  { name: 'D', rang: 12 },
  { name: 'K', rang: 13 },
  { name: 'A', rang: 14 },
]


export function neuesDeck() {
  return farben.flatMap((farbe) =>
    werte.map((wert) => ({
      ...wert,
      symbol: farbe.symbol,
      farbe: farbe.name,
      rot: farbe.rot,
      id: `${farbe.name}-${wert.name}`,
    })),
  )
}
export function mischen(karten) {
  const deck = [...karten]

  for (let i = deck.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1))
    ;[deck[i], deck[j]] = [deck[j], deck[i]]
  }

  return deck
}

export function sortiereHand(hand) {
  return [...hand].sort(
    (a, b) =>
      b.rang - a.rang ||
      farben.findIndex((f) => f.name === a.farbe) -
        farben.findIndex((f) => f.name === b.farbe),
  )
}

export function istVierling(karten) {
  if (!karten || karten.length !== 4) {
    return false
  }

  const rang = karten[0]?.rang

  return (
    rang !== undefined &&
    karten.every((karte) => karte.rang === rang)
  )
}

export function bewertePack(karten) {
  if (!karten || (karten.length !== 3 && karten.length !== 4)) {
    return { rang: 0, kartenwerte: [], name: 'Unvollständig' }
  }

  const werte = karten
    .map((karte) => Number(karte.rang))
    .sort((a, b) => b - a)

  const zaehler = {}
  karten.forEach((karte) => {
    zaehler[karte.rang] = (zaehler[karte.rang] || 0) + 1
  })

  const gruppen = Object.entries(zaehler)
    .map(([rang, anzahl]) => ({ rang: Number(rang), anzahl }))
    .sort((a, b) => b.anzahl - a.anzahl || b.rang - a.rang)

  const gleicheFarbe = karten.every(
    (karte) => karte.farbe === karten[0].farbe,
  )

  // Vierling
  if (karten.length === 4 && gruppen[0].anzahl === 4) {
    return {
      rang: 7,
      kartenwerte: [gruppen[0].rang],
      name: 'Vierling',
    }
  }

  if (karten.length !== 3) {
    return { rang: 0, kartenwerte: [], name: 'Unvollständig' }
  }

  const [a, b, c] = werte

  const strasse =
    (a - b === 1 && b - c === 1) ||
    (a === 14 && b === 3 && c === 2)

  // 2. Drilling
  if (gruppen[0].anzahl === 3) {
    return {
      rang: 6,
      kartenwerte: [gruppen[0].rang],
      name: 'Drilling',
    }
  }

  // 3. Straße gleicher Farbe
  if (gleicheFarbe && strasse) {
    return {
      rang: 5,
      kartenwerte: werte,
      name: 'Straße gleicher Farbe',
    }
  }

  // 4. Straße unterschiedlicher Farbe
  if (strasse) {
    return {
      rang: 4,
      kartenwerte: werte,
      name: 'Straße unterschiedlicher Farbe',
    }
  }

  // 5. Falush: gleiche Farbe, aber keine Straße
  if (gleicheFarbe) {
    return {
      rang: 3,
      kartenwerte: werte,
      name: 'Falush',
    }
  }

  // 6. Paar
  if (gruppen[0].anzahl === 2) {
    return {
      rang: 2,
      kartenwerte: [
        gruppen[0].rang,
        ...gruppen
          .filter((gruppe) => gruppe.anzahl === 1)
          .map((gruppe) => gruppe.rang),
      ],
      name: 'Paar',
    }
  }

  // 7. Einzelne Karten
  return {
    rang: 1,
    kartenwerte: werte,
    name: 'Einzelne Karte',
  }
}

export function vergleichePacks(packA, packB) {
  const a = bewertePack(packA)
  const b = bewertePack(packB)

  if (a.rang !== b.rang) {
    return a.rang > b.rang ? 1 : -1
  }

  const laenge = Math.max(
    a.kartenwerte.length,
    b.kartenwerte.length,
  )

  for (let i = 0; i < laenge; i++) {
    const wertA = a.kartenwerte[i] || 0
    const wertB = b.kartenwerte[i] || 0

    if (wertA !== wertB) {
      return wertA > wertB ? 1 : -1
    }
  }

  return 0
}
