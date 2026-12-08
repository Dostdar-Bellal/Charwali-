import { createClient } from '@supabase/supabase-js'

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL?.trim()
const supabaseKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY?.trim()
const erwarteteProjektRef = import.meta.env.VITE_SUPABASE_PROJECT_REF?.trim()

function konfigurationPruefen() {
  if (!supabaseUrl || !supabaseKey) {
    return 'Supabase-Konfiguration fehlt. Prüfe VITE_SUPABASE_URL und VITE_SUPABASE_PUBLISHABLE_KEY.'
  }

  let url
  try {
    url = new URL(supabaseUrl)
  } catch {
    return 'VITE_SUPABASE_URL ist ungültig.'
  }

  if (!['https:', 'http:'].includes(url.protocol)) return 'VITE_SUPABASE_URL ist ungültig.'
  if (erwarteteProjektRef && url.origin !== `https://${erwarteteProjektRef}.supabase.co`) {
    return 'Die Supabase-URL passt nicht zur konfigurierten Projekt-Referenz. Prüfe VITE_SUPABASE_URL und VITE_SUPABASE_PROJECT_REF.'
  }

  return ''
}

export const supabaseKonfigurationsfehler = konfigurationPruefen()

export const passwortWiederherstellungsPfad = '/?passwort=neu'
export const istPasswortWiederherstellung = new URLSearchParams(window.location.search).get('passwort') === 'neu'

const bisherigerSitzungsschluessel = supabaseKonfigurationsfehler ? null
  : `sb-${new URL(supabaseUrl).hostname.split('.')[0]}-auth-token`
const sitzungsschluessel = `${bisherigerSitzungsschluessel}-${crypto.getRandomValues(new Uint32Array(4)).join('-')}`
const tabSpeicherschluessel = (key) => key.replace(sitzungsschluessel, bisherigerSitzungsschluessel)

// Supabase verwendet storageKey auch für BroadcastChannel. Nur der Speicher bleibt über Reloads erhalten.
const tabSpeicher = {
  getItem: (key) => window.sessionStorage.getItem(tabSpeicherschluessel(key)),
  setItem: (key, wert) => window.sessionStorage.setItem(tabSpeicherschluessel(key), wert),
  removeItem: (key) => window.sessionStorage.removeItem(tabSpeicherschluessel(key)),
}

export const supabase = supabaseKonfigurationsfehler ? null : createClient(supabaseUrl, supabaseKey, {
  auth: {
    storageKey: sitzungsschluessel,
    storage: tabSpeicher,
    persistSession: true,
    autoRefreshToken: true,
    // Der Callback benötigt den im selben Tab hinterlegten PKCE-Verifier.
    flowType: 'pkce',
    detectSessionInUrl: !istPasswortWiederherstellung && new URLSearchParams(window.location.search).has('code'),
  },
})

// Diese Sitzung gilt nur für den verifizierten Wiederherstellungslink.
export function wiederherstellungsClient() {
  return createClient(supabaseUrl, supabaseKey, {
    auth: {
      storageKey: 'charwali-passwort-wiederherstellung',
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  })
}

// Erst nach dem Profilabgleich wird die Sitzung in den aktuellen Tab übernommen.
export function anmeldePruefClient() {
  return createClient(supabaseUrl, supabaseKey, {
    auth: {
      storageKey: `charwali-anmeldepruefung-${crypto.getRandomValues(new Uint32Array(4)).join('-')}`,
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
    },
  })
}
