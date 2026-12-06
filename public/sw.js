const offlineAntwort = '<!doctype html><html lang="de"><meta charset="utf-8">' +
  '<meta name="viewport" content="width=device-width, initial-scale=1">' +
  '<title>CHARWALI · Offline</title>' +
  '<body style="color:#fff4cc;background:#102719;font:1rem system-ui;padding:1rem">' +
  '<h1>CHARWALI</h1><p>Für das Spiel brauchst du eine Internetverbindung.</p>' +
  '<a style="color:inherit" href="/">Erneut versuchen</a></body></html>'

self.addEventListener('install', (event) => {
  event.waitUntil(self.skipWaiting())
})

self.addEventListener('activate', (event) => {
  event.waitUntil(self.clients.claim())
})

self.addEventListener('fetch', (event) => {
  const { request } = event
  if (request.method !== 'GET' || request.mode !== 'navigate' ||
      new URL(request.url).origin !== self.location.origin) return

  // Konten, Karten und Guthaben bleiben ausschließlich im Online-Spiel.
  event.respondWith(fetch(request).catch(() => new Response(offlineAntwort, {
    headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' },
    status: 503,
  })))
})
