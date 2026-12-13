import { useEffect, useRef, useState } from 'react'

const schluessel = 'charwali-letzter-spieler'
const normal = wert => wert.trim().toLowerCase()

// Nur die zuletzt bestätigte Adresse zuordnen. Kein Zugriff auf das Passwort.
async function kennung(email) {
  if (!email || !crypto.subtle) return ''
  const bytes = new TextEncoder().encode(normal(email))
  return btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))))
}

export function letztenSpielerLesen() {
  try {
    const daten = JSON.parse(localStorage.getItem(schluessel))
    if (typeof daten?.name !== 'string' || !daten.name.trim() || !Number.isFinite(daten.angemeldetAm)) return null
    return {
      name: daten.name, angemeldetAm: daten.angemeldetAm,
      email: typeof daten.email === 'string' ? daten.email : '',
      kennung: daten.kennung,
      foto: typeof daten.foto === 'string' && daten.foto.startsWith('data:image/jpeg;base64,') ? daten.foto : null,
    }
  } catch {
    return null
  }
}

export function useProfilhinweis(name, zeit, adresse, foto, wunsch) {
  useEffect(() => {
    if (!name || !adresse) return
    let aktiv = true
    const angemeldetAm = Date.parse(zeit) || 0
    kennung(adresse).then(hash => {
      const bisher = letztenSpielerLesen()
      if (!aktiv || (bisher && bisher.angemeldetAm > angemeldetAm)) return
      const merken = wunsch.current?.adresse === normal(adresse)
        ? wunsch.current.merken : bisher?.email && normal(bisher.email) === normal(adresse)
      const daten = { name, angemeldetAm, kennung: hash, foto: foto || null }
      if (merken) daten.email = adresse
      localStorage.setItem(schluessel, JSON.stringify(daten))
    }).catch(() => { /* Anmelden funktioniert auch ohne lokalen Speicher. */ })
    return () => { aktiv = false }
  }, [name, zeit, adresse, foto, wunsch])
}

export function useAnmeldehilfe(letzter, aktiv, name) {
  const formular = useRef(null)
  const [adresse, setAdresse] = useState(letzter?.email || '')
  const [treffer, setTreffer] = useState('')
  const [automatisch, setAutomatisch] = useState(false)
  const [anderes, setAnderes] = useState(false)
  const [korrektur, setKorrektur] = useState(false)
  const [merken, setMerken] = useState(Boolean(letzter?.email))

  useEffect(() => {
    if (!aktiv || anderes || !letzter?.kennung || !adresse) return
    let aktuell = true
    kennung(adresse).then(hash => {
      if (aktuell) setTreffer(hash === letzter.kennung ? adresse : '')
    }).catch(() => {})
    return () => { aktuell = false }
  }, [aktiv, anderes, adresse, letzter])

  useEffect(() => {
    const form = formular.current
    if (!aktiv || !form) return
    const mail = form.elements.namedItem('email')
    const pw = form.elements.namedItem('password')
    // Passwortmanager können Felder nach dem ersten Rendern ohne change füllen.
    let vorher = letzter?.email || ''
    const erkennen = () => {
      setAdresse(mail.value)
      if (!anderes && letzter?.email && normal(vorher) === normal(letzter.email) &&
          normal(mail.value) !== normal(letzter.email)) setMerken(false)
      vorher = mail.value
      setAutomatisch(!pw.matches(':placeholder-shown') &&
        pw.matches(':is(:autofill, :-webkit-autofill)'))
    }
    erkennen()
    form.addEventListener('input', erkennen)
    form.addEventListener('change', erkennen)
    window.addEventListener('pageshow', erkennen)
    const timer = letzter?.kennung && !anderes ? setInterval(erkennen, 500) : null
    return () => {
      clearInterval(timer)
      form.removeEventListener('input', erkennen)
      form.removeEventListener('change', erkennen)
      window.removeEventListener('pageshow', erkennen)
    }
  }, [aktiv, anderes, letzter])

  function wechseln() {
    try {
      localStorage.removeItem(schluessel)
    } catch { /* Auch ohne Speicher kann das Konto gewechselt werden. */ }
    setAnderes(true)
    setAdresse('')
    setTreffer('')
    setAutomatisch(false)
    setMerken(false)
  }

  const bekannt = Boolean(aktiv && !anderes && adresse && treffer === adresse && name === letzter?.name)
  return { formular, adresse, bekannt, kompakt: bekannt && automatisch && !korrektur,
    anderes, wechseln, merken, setMerken, korrigieren: () => setKorrektur(true) }
}
