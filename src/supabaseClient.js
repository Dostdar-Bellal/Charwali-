import { createClient } from '@supabase/supabase-js'

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL
const supabaseKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

export const passwortWiederherstellungsPfad = '/?passwort=neu'
export const istPasswortWiederherstellung = new URLSearchParams(window.location.search).get('passwort') === 'neu'

export const supabase = createClient(supabaseUrl, supabaseKey, {
  auth: {
    storage: window.sessionStorage,
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: !istPasswortWiederherstellung,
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
