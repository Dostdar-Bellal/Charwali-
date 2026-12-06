import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'

const zwischenHaenden = ['bereit', 'warten', 'auswertung', 'vierling', 'fertig']
const leer = []

export default function useTischkommunikation(tischId, benutzerId, sitzNummer, phase) {
  const [zustand, setZustand] = useState(null)
  const [stumm, setStumm] = useState({})
  const [ausgeblendet, setAusgeblendet] = useState({})
  const pause = zwischenHaenden.includes(phase)

  useEffect(() => {
    if (!tischId || !benutzerId || !pause) return
    let aktiv = true
    let timer
    let ablaufTimer
    const sitz = { tischId, benutzerId, sitzNummer }
    const passt = (alt) => alt?.tischId === tischId && alt.benutzerId === benutzerId && alt.sitzNummer === sitzNummer

    async function laden() {
      const beginn = performance.now()
      const { data, error } = await supabase.rpc('charwali_tischkommunikation_lesen', { p_tisch: tischId })
      if (!aktiv) return
      const jetzt = performance.now()
      const nachrichten = data?.nachrichten ?? leer
      const serverzeit = Date.parse(data?.serverzeit)
      const reaktionen = nachrichten.filter((n) => n.art === 'smiley').map((n) => ({
        ...n, endet: beginn + Date.parse(n.erstellt_am) + 3000 - serverzeit,
      })).filter((n) => n.endet > jetzt)
      const signatur = `${error?.message ?? ''}/${data?.offen}/${nachrichten.map((n) => n.id).join(',')}`
      setZustand((alt) => passt(alt) && alt.signatur === signatur
          && alt.reaktionen.map((n) => n.id).join(',') === reaktionen.map((n) => n.id).join(',')
        ? alt : { ...sitz, signatur, offen: data?.offen, fehler: Boolean(error), nachrichten, reaktionen })

      function ablauf(plan) {
        const naechster = Math.min(...plan.map((n) => n.endet))
        if (!Number.isFinite(naechster)) return
        ablaufTimer = setTimeout(() => {
          const jetzt = performance.now()
          const rest = plan.filter((n) => n.endet > jetzt)
          if (aktiv) setZustand((alt) => passt(alt) ? { ...alt, reaktionen: rest } : alt)
          ablauf(rest)
        }, Math.max(naechster - performance.now(), 10))
      }
      clearTimeout(ablaufTimer)
      ablauf(reaktionen)
      timer = setTimeout(laden, 850)
    }

    laden()
    return () => { aktiv = false; clearTimeout(timer); clearTimeout(ablaufTimer) }
  }, [tischId, benutzerId, sitzNummer, pause])

  const aktuell = zustand?.tischId === tischId && zustand?.benutzerId === benutzerId &&
    zustand?.sitzNummer === sitzNummer ? zustand : null
  const stummeSpieler = stumm[benutzerId] ?? leer
  const offen = pause && aktuell?.offen
  const sichtbar = (n) => !stummeSpieler.includes(n.spieler_id) && !ausgeblendet[n.id]
  const reaktionen = Object.fromEntries((offen ? aktuell.reaktionen : leer)
    .filter(sichtbar).map((n) => [n.spieler_id, n.nachricht]))
  function stummschalten(id) {
    setStumm((alt) => {
      const liste = alt[benutzerId] ?? leer
      return { ...alt, [benutzerId]: liste.includes(id) ? liste.filter((person) => person !== id) : [...liste, id] }
    })
  }
  return {
    reaktionen, pause, stummeSpieler, stummschalten, offen,
    fehler: aktuell?.fehler,
    nachrichten: (offen ? aktuell.nachrichten : leer).filter(sichtbar),
    ausblenden: (id) => setAusgeblendet((alt) => ({ ...alt, [id]: true })),
  }
}
