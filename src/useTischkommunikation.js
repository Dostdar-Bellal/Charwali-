import { useEffect, useEffectEvent, useRef, useState } from 'react'
import { supabase } from './supabaseClient.js'

const zwischenHaenden = ['bereit', 'warten', 'auswertung', 'vierling', 'fertig']
const leer = []

export default function useTischkommunikation(tischId, benutzerId, sitzNummer, phase, benachrichtigungston) {
  const [zustand, setZustand] = useState(null)
  const [stumm, setStumm] = useState({})
  const [ausgeblendet, setAusgeblendet] = useState({})
  const pause = zwischenHaenden.includes(phase)

  const sitzKey = JSON.stringify([tischId, benutzerId, sitzNummer])
  const [offenerChat, setOffenerChat] = useState(null)
  const [tonAn, setTonAn] = useState(true)
  const [ungelesen, setUngelesen] = useState(null)
  const empfangen = useRef(null)
  const aufgeklappt = offenerChat === sitzKey
  const stummeSpieler = stumm[benutzerId] ?? leer

  const neueNachrichten = useEffectEvent((abrufSitz, nachrichten) => {
    if (abrufSitz !== sitzKey || !pause) return leer
    const ersterAbruf = empfangen.current?.sitzKey !== sitzKey
    if (ersterAbruf) empfangen.current = { sitzKey, ids: new Set() }
    const ids = empfangen.current.ids
    const neu = nachrichten.filter((n) => !ids.has(n.id))
    for (const n of neu) ids.add(n.id)

    const eingehend = neu.filter((n) => n.spieler_id !== benutzerId && !stummeSpieler.includes(n.spieler_id))
    if (eingehend.length && !aufgeklappt) {
      const aktuelleIds = new Set(nachrichten.map((n) => n.id))
      setUngelesen((alt) => ({
        sitzKey,
        nachrichten: [
          ...(alt?.sitzKey === sitzKey ? alt.nachrichten.filter((n) => aktuelleIds.has(n.id)) : []),
          ...eingehend,
        ],
      }))
    }
    if (eingehend.length && !ersterAbruf && tonAn) benachrichtigungston()
    return neu.filter((n) => !stummeSpieler.includes(n.spieler_id))
  })

  useEffect(() => {
    if (!tischId || !benutzerId || !pause) return
    let aktiv = true
    let timer
    let reaktionen = leer
    const sitz = { tischId, benutzerId, sitzNummer }
    const passt = (alt) => alt?.tischId === tischId && alt.benutzerId === benutzerId && alt.sitzNummer === sitzNummer

    async function laden() {
      const beginn = performance.now()
      const { data, error } = await supabase.rpc('charwali_tischkommunikation_lesen', { p_tisch: tischId })
      if (!aktiv) return
      const jetzt = performance.now()
      const nachrichten = data?.nachrichten ?? leer
      const serverzeit = Date.parse(data?.serverzeit)
      const neu = data?.offen ? neueNachrichten(sitzKey, nachrichten) : leer
      const neueSmileys = neu.filter((n) => n.art === 'smiley' &&
        Date.parse(n.erstellt_am) + 5000 > serverzeit + (jetzt - beginn))
      const aktuelleReaktionen = data?.offen
        ? [...reaktionen.filter((n) => n.endet > jetzt), ...neueSmileys.map((n) => ({ ...n, endet: jetzt + 5000 }))]
        : leer
      reaktionen = aktuelleReaktionen
      const signatur = `${error?.message ?? ''}/${data?.offen}/${nachrichten.map((n) => n.id).join(',')}`
      setZustand((alt) => passt(alt) && alt.signatur === signatur
          && alt.reaktionen.map((n) => n.id).join(',') === aktuelleReaktionen.map((n) => n.id).join(',')
        ? alt : { ...sitz, signatur, offen: data?.offen, fehler: Boolean(error), nachrichten, reaktionen: aktuelleReaktionen })

      timer = setTimeout(laden, 850)
    }

    laden()
    return () => { aktiv = false; clearTimeout(timer) }
  }, [tischId, benutzerId, sitzNummer, sitzKey, pause])

  const ablaufplan = zustand?.reaktionen
  useEffect(() => {
    if (!ablaufplan?.length) return
    const naechster = Math.min(...ablaufplan.map((n) => n.endet))
    const timer = setTimeout(() => {
      const jetzt = performance.now()
      setZustand((alt) => alt?.reaktionen === ablaufplan
        ? { ...alt, reaktionen: ablaufplan.filter((n) => n.endet > jetzt) } : alt)
    }, Math.max(naechster - performance.now(), 10))
    return () => clearTimeout(timer)
  }, [ablaufplan])

  const aktuell = zustand?.tischId === tischId && zustand?.benutzerId === benutzerId &&
    zustand?.sitzNummer === sitzNummer ? zustand : null
  const offen = pause && aktuell?.offen
  const sichtbar = (n) => !stummeSpieler.includes(n.spieler_id) && !ausgeblendet[n.id]
  const reaktionen = Object.fromEntries((offen ? aktuell.reaktionen : leer)
    .filter(sichtbar).map((n) => [n.spieler_id, n.nachricht]))
  const verlauf = (offen ? aktuell.nachrichten : leer).filter(sichtbar)
  const sichtbareIds = new Set(verlauf.map((n) => n.id))
  const anzahlUngelesen = !aufgeklappt && ungelesen?.sitzKey === sitzKey
    ? ungelesen.nachrichten.filter((n) => sichtbareIds.has(n.id)).length : 0

  function chatUmschalten() {
    setOffenerChat(aufgeklappt ? null : sitzKey)
    if (!aufgeklappt) setUngelesen(null)
  }

  function stummschalten(id) {
    setUngelesen((alt) => alt?.sitzKey === sitzKey
      ? { ...alt, nachrichten: alt.nachrichten.filter((n) => n.spieler_id !== id) } : alt)
    setStumm((alt) => {
      const liste = alt[benutzerId] ?? leer
      return { ...alt, [benutzerId]: liste.includes(id) ? liste.filter((person) => person !== id) : [...liste, id] }
    })
  }
  return {
    reaktionen, pause, stummeSpieler, stummschalten, offen, aufgeklappt, chatUmschalten, anzahlUngelesen, tonAn, setTonAn,
    fehler: aktuell?.fehler,
    nachrichten: verlauf,
    ausblenden: (id) => setAusgeblendet((alt) => ({ ...alt, [id]: true })),
  }
}
