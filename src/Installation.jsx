import { useEffect, useState } from 'react'

export default function Installation() {
  const [dialog, setDialog] = useState(null)
  const [installiert, setInstalliert] = useState(() =>
    window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true)
  const [hilfe, setHilfe] = useState(false)

  useEffect(() => {
    function installierbar(event) {
      event.preventDefault()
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
  return (
    <div className="pwa-installation">
      <button type="button" aria-expanded={dialog ? undefined : hilfe} onClick={async () => {
        if (!dialog) return setHilfe(!hilfe)
        setDialog(null)
        await dialog.prompt().catch(() => setHilfe(true))
      }}>CHARWALI installieren</button>
      {hilfe && <p>Auf iPhone oder iPad in Safari „Teilen“ und „Zum Home-Bildschirm“ wählen.
        In Chrome oder Edge die Installationsoption im Browsermenü wählen.
        Auf dem Mac in Safari unter „Ablage“ die Option „Zum Dock hinzufügen“ wählen, sofern verfügbar.</p>}
    </div>
  )
}
