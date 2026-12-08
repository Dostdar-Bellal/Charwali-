import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App_neu.jsx'
import { NeuesPasswort } from './PasswortWiederherstellung.jsx'
import { istPasswortWiederherstellung, supabaseKonfigurationsfehler } from './supabaseClient.js'
import Rechtsseite from './Rechtstexte.jsx'


const url = new URL(window.location.href)
const seite = url.searchParams.get('recht')
const sprache = url.searchParams.get('lang') === 'en' ? 'en' : 'de'
if (seite !== null) document.documentElement.lang = sprache
const tokenHash = istPasswortWiederherstellung ? new URLSearchParams(url.hash.slice(1)).get('token_hash') : null
if (istPasswortWiederherstellung && url.hash) {
  url.hash = ''
  window.history.replaceState(window.history.state, '', url.href)
}

createRoot(document.getElementById('root')).render(
  <StrictMode>
    {seite !== null && !istPasswortWiederherstellung ? <Rechtsseite seite={seite} sprache={sprache} />
      : supabaseKonfigurationsfehler ? <main className="charwali">
          <h1>CHARWALI</h1>
          <p role="alert">{supabaseKonfigurationsfehler}</p>
        </main>
        : istPasswortWiederherstellung ? <NeuesPasswort tokenHash={tokenHash} /> : <App />}
  </StrictMode>,
)

if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  navigator.serviceWorker.register('/sw.js').catch((error) => {
    console.warn('CHARWALI-Service-Worker konnte nicht registriert werden.', error)
  })
}
