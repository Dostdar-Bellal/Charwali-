import { useEffect, useState } from 'react'

export default function Installation() {
  const [dialog, setDialog] = useState(null)
  const [installiert, setInstalliert] = useState(() =>
    window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true)
  const [hilfe, setHilfe] = useState(false)

  useEffect(() => {
    function installierbar(event) {
      event.preventDefault()
      setHilfe(false)
      setDialog(event)
    }
    function abgeschlossen() {
      setInstalliert(true)
      setDialog(null)
    }
    window.addEventListener('beforeinstallprompt', installierbar)
    window.addEventListener('appinstalled', abgeschlossen)
    return () => {
      window.removeEventListener('beforeinstallprompt', installierbar)
      window.removeEventListener('appinstalled', abgeschlossen)
    }
  }, [])

  if (installiert) return null
  const englisch = navigator.language.startsWith('en')
  const apple = /iPhone|iPad|iPod/.test(navigator.userAgent) ||
    (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
  const anleitung = apple
    ? (englisch
        ? 'Open in Safari. Tap Share, then Add to Home Screen. Enable Open as Web App if shown and tap Add.'
        : 'Öffne die Seite in Safari. Tippe auf „Teilen“ und „Zum Home-Bildschirm“. Aktiviere falls verfügbar „Als Web-App öffnen“ und tippe auf „Hinzufügen“.')
    : (englisch
        ? 'In Chrome or Edge, open the menu and choose Install app or Add to Home screen. On Mac, use File → Add to Dock in Safari.'
        : 'Öffne in Chrome oder Edge das Menü und wähle „App installieren“ oder „Zum Startbildschirm hinzufügen“. Auf dem Mac in Safari „Ablage“ → „Zum Dock hinzufügen“ wählen.')
  return (
    <div className="pwa-installation" lang={englisch ? 'en' : 'de'}>
      <button type="button" aria-expanded={dialog ? undefined : hilfe} onClick={async () => {
        if (!dialog) return setHilfe(!hilfe)
        setDialog(null)
        await dialog.prompt().catch(() => setHilfe(true))
      }}>{englisch ? 'Install CHARWALI' : 'CHARWALI installieren'}</button>
      {hilfe && <p role="status">{anleitung}</p>}
    </div>
  )
}
