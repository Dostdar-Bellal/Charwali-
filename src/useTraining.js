import { useCallback, useEffect, useRef, useState } from 'react'
import { supabase } from './supabaseClient.js'

export default function useTraining(konto, aktiv) {
  const [stand, setStand] = useState(null)
  const [fehler, setFehler] = useState('')
  const abbruch = useRef(null)
  const warteschlange = useRef(Promise.resolve())

  const anfragen = useCallback((aktion, raum = null, anzahl = null, argumente = {}) => {
    const abbrechen = aktion === 'einzelabbruch'
    if (abbruch.current) return Promise.resolve({ data: null, error: null })
    if (abbrechen) abbruch.current = raum
    const anfrage = warteschlange.current.then(async () => {
      // Keine wartenden Status- oder Entwurfsaufrufe vor dem Abbruch nachholen.
      if (abbruch.current && !abbrechen) return { data: null, error: null }
      const { data, error } = abbrechen
        ? await supabase.rpc('charwali_einzeltraining_abbrechen', {
          p_raum: raum, p_hand_id: argumente.handId ?? null,
        })
        : await supabase.rpc('charwali_training', {
          p_aktion: aktion, p_raum: raum, p_anzahl: anzahl, p_argumente: argumente,
        })
      if (data && (!abbruch.current || abbrechen)) setStand({ ...data, konto })
      if (aktion !== 'status') setFehler(error?.message ?? '')
      return { data, error }
    })
    warteschlange.current = anfrage.catch(() => {}).finally(() => {
      if (abbrechen) abbruch.current = null
    })
    return anfrage
  }, [konto])

  const eigenerStand = aktiv && stand?.konto === konto ? stand : null
  const raum = eigenerStand?.raum
  useEffect(() => {
    if (!konto || !aktiv) return
    let laedt = false
    const laden = async () => {
      if (laedt) return
      laedt = true
      try {
        await anfragen('status')
      } finally {
        laedt = false
      }
    }
    void laden()
    const timer = setInterval(laden, raum ? 750 : 2500)
    return () => clearInterval(timer)
  }, [konto, aktiv, raum, anfragen])

  return { anfragen, stand: eigenerStand, fehler }
}
