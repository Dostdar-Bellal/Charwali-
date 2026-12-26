import { useEffect, useState } from 'react'
import { supabase } from './supabaseClient.js'
import { en, Icon } from './LobbyUI.jsx'

export default function OnlineAnzeige({ sichtbar }) {
  const [stand, setStand] = useState(null)
  useEffect(() => {
    let anfrage
    let timer
    function stoppen() {
      clearTimeout(timer)
      anfrage?.abort()
    }
    async function melden() {
      stoppen()
      if (document.hidden || !navigator.onLine) {
        setStand(null)
        return
      }
      const lauf = new AbortController()
      anfrage = lauf
      const limit = setTimeout(() => lauf.abort(), 9000)
      let neu = null
      try {
        const { data, error } = await supabase.rpc('charwali_online').abortSignal(lauf.signal)
        if (!error && Number.isSafeInteger(data?.menschen) && data.menschen > 0 &&
          Number.isSafeInteger(data.tische) && data.tische >= 0) neu = data
      } catch {
        // Keine erfundenen Zahlen bei einem Verbindungsfehler.
      } finally {
        clearTimeout(limit)
        if (anfrage === lauf) {
          setStand(neu)
          timer = setTimeout(melden, 25000)
        }
      }
    }
    function wechsel() {
      stoppen()
      anfrage = null
      melden()
    }
    wechsel()
    document.addEventListener('visibilitychange', wechsel)
    window.addEventListener('online', wechsel)
    window.addEventListener('offline', wechsel)
    return () => {
      stoppen()
      anfrage = null
      document.removeEventListener('visibilitychange', wechsel)
      window.removeEventListener('online', wechsel)
      window.removeEventListener('offline', wechsel)
    }
  }, [])
  if (!sichtbar) return null
  const tische = en ? (stand?.tische === 1 ? 'active table' : 'active tables')
    : (stand?.tische === 1 ? 'aktiver Tisch' : 'aktive Tische')
  return (
    <div role="status" style={{display:'flex',flexWrap:'wrap',justifyContent:'center',gap:'3px 14px',fontSize:14,fontVariantNumeric:'tabular-nums',color:'var(--ink)'}}>
      <span><span aria-hidden="true" style={{color:stand ? '#28b875' : 'currentColor'}}>●</span> {stand?.menschen ?? '–'} {en ? (stand?.menschen === 1 ? 'player online' : 'players online') : 'Spieler online'}</span>
      <span style={{display:'inline-flex',alignItems:'center',gap:5}}><Icon id="tables" />{stand?.tische ?? '–'} {tische}</span>
    </div>
  )
}
