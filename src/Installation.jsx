import { useState, useSyncExternalStore } from 'react'

const schluessel = 'charwali-installiert'
const appModus = window.matchMedia('(display-mode: standalone), (display-mode: window-controls-overlay)')
const listener = new Set()
function abonnieren(fn) {
  listener.add(fn)
  return () => listener.delete(fn)
}

function installiertMerken(wert) {
  try {
    if (wert) localStorage.setItem(schluessel, '1')
    else localStorage.removeItem(schluessel)
  } catch { /* Privater Modus */ }
}

function bereitsInstalliert() {
  try { return localStorage.getItem(schluessel) === '1' } catch { return false }
}

let status = 'hilfe'
function aktualisieren(wert) {
  status = wert
  listener.forEach(fn => fn())
}

function installiert() {
  window.charwaliInstallPrompt = null
  installiertMerken(true)
  aktualisieren('installiert')
}

function erkennen() {
  if (appModus.matches || navigator.standalone) return installiert()
  if (window.charwaliInstallPrompt) {
    // Ein neues Angebot ist auch nach einer Deinstallation maßgeblich.
    installiertMerken(false)
    return aktualisieren('bereit')
  }
  aktualisieren(bereitsInstalliert() ? 'installiert' : 'hilfe')
  navigator.getInstalledRelatedApps?.().then(apps => {
    if (status === 'hilfe' && apps.some(app => app.platform === 'webapp' &&
      app.url === new URL('/manifest.webmanifest', location.origin).href)) installiert()
  }).catch(() => {})
}

window.addEventListener('beforeinstallprompt', erkennen)
window.addEventListener('appinstalled', installiert)
window.addEventListener('pageshow', erkennen)
window.addEventListener('storage', event => {
  if (event.key === schluessel && event.newValue === '1') installiert()
})
appModus.addEventListener?.('change', erkennen)
erkennen()

function anleitung(en) {
  const agent = navigator.userAgent
  if (/iPhone|iPad|iPod/.test(agent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) {
    return en
      ? 'Open charwali.com in Safari. Tap Share, then Add to Home Screen. Enable Open as Web App if shown and tap Add.'
      : 'Öffne charwali.com in Safari. Tippe auf „Teilen“ und „Zum Home-Bildschirm“. Aktiviere falls verfügbar „Als Web-App öffnen“ und tippe auf „Hinzufügen“.'
  }
  if (/Android/.test(agent)) return en
    ? 'Open charwali.com in a regular Chrome tab. Tap ⋮, then Add to Home screen and Install.'
    : 'Öffne charwali.com in einem normalen Chrome-Tab. Tippe auf ⋮, dann auf „Zum Startbildschirm hinzufügen“ und „Installieren“.'
  if (/Macintosh/.test(agent) && !/Chrome/.test(agent)) return en
    ? 'In Safari choose File → Add to Dock.' : 'Wähle in Safari „Ablage“ → „Zum Dock hinzufügen“.'
  return en
    ? 'In a regular Chrome window, click the install icon in the address bar or choose ⋮ → Cast, save, and share → Install page as app.'
    : 'Klicke im normalen Chrome-Fenster auf das Installationssymbol in der Adressleiste oder wähle ⋮ → „Streamen, speichern und teilen“ → „Seite als App installieren“.'
}

export default function Installation() {
  const zustand = useSyncExternalStore(abonnieren, () => status)
  const [hilfe, setHilfe] = useState(false)
  const en = navigator.language.startsWith('en')
  if (zustand === 'installiert') return null

  async function starten() {
    const dialog = window.charwaliInstallPrompt
    if (!dialog) return setHilfe(!hilfe)
    window.charwaliInstallPrompt = null
    aktualisieren('wartet')
    setHilfe(false)
    try {
      const entscheidung = await dialog.prompt() ?? await dialog.userChoice
      if (status === 'wartet' && entscheidung?.outcome === 'accepted') aktualisieren('angenommen')
    } catch {
      setHilfe(true)
    } finally {
      if (status === 'wartet') aktualisieren('hilfe')
    }
  }

  if (zustand === 'angenommen') return null
  return <div className="pwa-installation" lang={en ? 'en' : 'de'}>
    <button type="button" disabled={zustand === 'wartet'}
      aria-expanded={zustand === 'hilfe' ? hilfe : undefined} onClick={starten}>
      {en ? 'Install CHARWALI' : 'CHARWALI installieren'}
    </button>
    {hilfe && zustand === 'hilfe' && <p role="status">{anleitung(en)}</p>}
  </div>
}
