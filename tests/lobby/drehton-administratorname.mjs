import assert from 'node:assert/strict'
import { chromium } from 'playwright-core'

const app = new URL(process.env.CHARWALI_TEST_APP ?? 'http://127.0.0.1:4173')
const api = 'http://127.0.0.1:54321'
const youtubeKanal = 'https://www.youtube.com/@Bellaljan99'
const youtubeVideo = 'https://youtu.be/f_xEGn9PFEQ'
assert.equal(app.hostname, '127.0.0.1')

const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
})
const konten = new Map([
  ['admin', { id: '00000000-0000-4000-8000-000000000001', name: 'Nasir60', admin: true }],
  ['zweiter', { id: '00000000-0000-4000-8000-000000000002', name: 'Zweiter', admin: true }],
  ['video', { id: '00000000-0000-4000-8000-000000000004', name: 'Videospieler', admin: false }],
  ['spieler', { id: '00000000-0000-4000-8000-000000000003', name: 'Dostdar', admin: false }],
])
const preise = [5, 10, 20, 50, 100, 200].map((token, index) => ({
  token, wahrscheinlichkeit: [30, 30, 20, 15, 4, 1][index],
}))

testlauf: try {
  const kontext = await browser.newContext({ viewport: { width: 390, height: 844 } })
  let konto
  let adminZugriffEntzogen = false
  let drehantwort = 'gewinn'
  let buchung = null
  const accessToken = [
    { alg: 'HS256', typ: 'JWT' }, { exp: Math.floor(Date.now() / 1000) + 3600 },
  ].map((teil) => Buffer.from(JSON.stringify(teil)).toString('base64url')).join('.') + '.bG9rYWw'
  let markierung = null
  let profilTestzustand = null
  const profilSchreibzugriffe = []
  const videoFortschritt = new Map()
  const videoAbschnitte = []
  let videoDrehungen = 0
  const fremdeAnfragen = []
  await kontext.route('**/*', async (route) => {
    const anfrage = route.request()
    const url = new URL(anfrage.url())
    if (url.origin === app.origin) return route.continue()
    if (url.href === youtubeKanal || url.href === youtubeVideo) {
      return route.fulfill({ contentType: 'text/plain', body: 'Lokales Linkziel' })
    }
    if (url.origin !== api) {
      fremdeAnfragen.push(url.origin)
      return route.abort()
    }
    const antwort = (json, status = 200) => route.fulfill({ json, status })
    switch (url.pathname) {
      case '/auth/v1/token': {
        konto = konten.get(anfrage.postDataJSON().email.split('@')[0])
        const user = { id: konto.id, email: anfrage.postDataJSON().email, aud: 'authenticated',
          user_metadata: { spieler_name: konto.name, is_admin: true, anzeigename: 'Dostdar' } }
        return antwort({ user, access_token: accessToken, refresh_token: 'lokaler-test',
          expires_in: 3600, token_type: 'bearer' })
      }
      case '/auth/v1/user':
        return antwort({ id: konto.id, aud: 'authenticated', user_metadata: { spieler_name: konto.name } })
      case '/auth/v1/logout':
        return route.fulfill({ status: 204 })
      case '/rest/v1/charwali_anzeigen':
      case '/rest/v1/rpc/charwali_feedback_admin':
      case '/rest/v1/rpc/charwali_anzeigen_admin':
      case '/rest/v1/charwali_lobby_anzeigen':
      case '/rest/v1/charwali_tische':
      case '/rest/v1/charwali_sitzplaetze':
      case '/rest/v1/rpc/charwali_lobby_tische':
      case '/rest/v1/rpc/charwali_tischbelegung':
        return antwort([])
      case '/rest/v1/charwali_profile':
        if (anfrage.method() !== 'GET') profilSchreibzugriffe.push(anfrage.method())
        if (profilTestzustand === 'verboten') {
          return antwort({ code: '42501', message: 'permission denied: PRIVATE_TEST_VALUE' }, 403)
        }
        if (profilTestzustand === 'fehlt') return antwort([])
        if (profilTestzustand === 'altschema' && url.searchParams.get('select')?.includes('profilfoto')) {
          return antwort({ code: '42703', message: 'column profilfoto does not exist' }, 400)
        }
        return antwort([{ spieler_name: konto.name }])
      case '/rest/v1/spielstaende':
        if (anfrage.method() !== 'GET') profilSchreibzugriffe.push(anfrage.method())
        return antwort({ spielstand: { token: konto.name === 'Videospieler'
          ? (videoFortschritt.get(konto.id)?.gewinn ?? 0) : buchung ? 220 : 200 } })
      case '/rest/v1/rpc/charwali_infovideo_status':
        return antwort(videoFortschritt.get(konto.id) ?? { abschnitt: 0, gewinn: null })
      case '/rest/v1/rpc/charwali_infovideo_fortschritt_45s': {
        const { p_abschnitt: abschnitt } = anfrage.postDataJSON()
        const vorher = videoFortschritt.get(konto.id) ?? { abschnitt: 0, gewinn: null }
        const fortschritt = abschnitt === vorher.abschnitt + 1 ? abschnitt : vorher.abschnitt
        videoFortschritt.set(konto.id, { ...vorher, abschnitt: fortschritt })
        videoAbschnitte.push(abschnitt)
        return antwort(fortschritt)
      }
      case '/rest/v1/rpc/charwali_infovideo_drehen': {
        const vorher = videoFortschritt.get(konto.id)
        assert.equal(vorher?.abschnitt, 4)
        videoDrehungen++
        videoFortschritt.set(konto.id, { ...vorher, gewinn: 10 })
        return antwort({ gewinn: 10 })
      }
      case '/rest/v1/rpc/charwali_training': return antwort({ rest: 10 })
      case '/rest/v1/rpc/charwali_ist_administrator':
        return antwort(konto.admin)
      case '/rest/v1/rpc/charwali_administration':
        return konto.admin && !adminZugriffEntzogen
          ? antwort({ tische: [], einnahmen: {}, spiele: 0, buchungenAnzahl: 0, buchungen: [] })
          : antwort({ message: 'Administratorberechtigung erforderlich.' }, 403)
      case '/rest/v1/rpc/charwali_gluecksrad_status':
        return antwort({ preise, serverzeit: new Date().toISOString(), naechsterDreh: buchung })
      case '/rest/v1/rpc/charwali_gluecksrad_drehen': {
        if (drehantwort === 'fehler') {
          markierung = anfrage.postDataJSON().p_anfrage_id
          return antwort({ message: 'Buchung fehlgeschlagen' }, 500)
        }
        if (markierung) {
          assert.equal(anfrage.postDataJSON().p_anfrage_id, markierung)
          markierung = null
        }
        const serverzeit = new Date()
        buchung = new Date(serverzeit.getTime() + 43_200_000).toISOString()
        return antwort({ serverzeit: serverzeit.toISOString(), naechsterDreh: buchung,
          gewinn: drehantwort === 'gewinn' ? 20 : null })
      }
      default:
        throw new Error('Unerwartete API-Anfrage ' + url.pathname)
    }
  })
  await kontext.addInitScript(() => {
    window.audioTest = { kontexte: 0, geschlossen: 0, toene: [] }
    window.AudioContext = class extends window.AudioContext {
      constructor() {
        super()
        window.audioTest.kontexte++
      }
      close() {
        window.audioTest.geschlossen++
        return super.close()
      }
      createOscillator() {
        const oscillator = super.createOscillator()
        const start = oscillator.start.bind(oscillator)
        oscillator.start = (zeit) => {
          window.audioTest.toene.push({ zeit, frequenz: oscillator.frequency.value,
            laeuft: this.state === 'running' })
          return start(zeit)
        }
        return oscillator
      }
    }
  })

  const seite = await kontext.newPage()
  const fehler = []
  seite.on('pageerror', (error) => fehler.push(error.message))
  const button = (name) => seite.getByRole('button', { name, exact: true })
  const warten = (text) => seite.getByText(text, { exact: true }).waitFor()
  const audio = () => seite.evaluate(() => window.audioTest)
  async function anmeldedatenSenden(name) {
    await seite.getByPlaceholder('Spielername').fill(konten.get(name).name)
    await seite.getByPlaceholder('E-Mail').fill(name + '@example.com')
    await seite.getByPlaceholder('Passwort', { exact: true }).fill('test-passwort')
    await button('Anmelden').click()
  }
  async function anmelden(name) {
    await anmeldedatenSenden(name)
    await warten('Angemeldet als: ' + konten.get(name).name)
  }

  await seite.goto(app.href)
  if (process.argv.includes('--bestandsanmeldung')) {
    profilTestzustand = 'verboten'
    await anmeldedatenSenden('admin')
    await seite.getByRole('status').filter({ hasText: /HTTP 403 · Code 42501 · Meldung: Die Datenbank verweigert/ }).waitFor()
    assert.equal(await seite.getByText('PRIVATE_TEST_VALUE', { exact: false }).count(), 0)
    assert.equal(await seite.evaluate(() => sessionStorage.length), 0)

    profilTestzustand = 'fehlt'
    await anmeldedatenSenden('admin')
    await seite.getByRole('status').filter({ hasText: /HTTP 200 · Code — · Meldung: Die Abfrage lieferte keinen/ }).waitFor()
    assert.equal(await seite.evaluate(() => sessionStorage.length), 0)

    profilTestzustand = 'altschema'
    await anmelden('admin')
    await warten('Dein Guthaben: 200 Token')
    await seite.getByRole('img', { name: 'Standard-Profilbild' }).first().waitFor()
    assert.deepEqual(profilSchreibzugriffe, [])
    assert.deepEqual(fehler, [])
    console.log('PASS Bestandsprofil ohne optionale Spalten, Guthaben, fehlendes Profil und maskierter API-Fehler')
    break testlauf
  }
  await anmelden('admin')
  await button('Administration').click()
  const name = seite.getByLabel('Administrator-Anzeigename')
  await name.fill(' Dostdar ')
  await button('Anzeigename speichern').click()
  await warten('Administrator: Dostdar')
  await warten('Angemeldet als: Nasir60')
  await seite.reload()
  await button('Administration').click()
  await warten('Administrator: Dostdar')
  await button('Schließen').click()
  adminZugriffEntzogen = true
  await button('Administration').click()
  await warten('Die Gebührenübersicht konnte nicht geladen werden.')
  assert.equal(await name.count(), 0)
  assert.equal(await seite.getByText('Administrator: Dostdar', { exact: true }).count(), 0)
  adminZugriffEntzogen = false
  await button('Abmelden').click()
  await anmelden('zweiter')
  await button('Administration').click()
  await name.waitFor()
  assert.equal(await name.inputValue(), '')
  await button('Abmelden').click()
  await anmelden('spieler')
  await warten('Dein Guthaben: 200 Token')
  assert.equal(await button('Administration').count(), 0)
  assert.deepEqual(profilSchreibzugriffe, [])
  console.log('Anzeigename, Profilname, Speicherung pro Konto und normaler Spieler geprüft')

  async function radOeffnen() {
    buchung = null
    await button('Glücksrad').click()
    await warten('Nächster kostenloser Dreh jetzt verfügbar')
    assert.deepEqual(await seite.locator('.gluecksrad-chancen li').allTextContents(),
      preise.map(({ token, wahrscheinlichkeit }) => token + ' Token ' + wahrscheinlichkeit + ' %'))
  }

  const drehknopf = button('Kostenlos drehen')
  const gewinn = 'Du hast 20 Token gewonnen. Der Gewinn wurde gutgeschrieben.'
  const gewinnfrequenzen = [523.25, 659.25, 783.99].map(Math.fround)

  await radOeffnen()
  await drehknopf.click()
  await button('Das Rad dreht …').waitFor()
  const animation = await seite.locator('.gluecksrad').evaluate((rad) => getComputedStyle(rad).transitionDuration)
  assert.equal(animation, '2.4s')
  const dreh = (await audio()).toene
  assert.equal(dreh.length, 20)
  assert.ok(dreh.every(({ laeuft, frequenz }, i) => laeuft && frequenz === (i % 2 ? 680 : 1050)))
  const abstaende = dreh.slice(1).map(({ zeit }, i) => zeit - dreh[i].zeit)
  assert.ok(abstaende.every((abstand, i) => i === 0 || abstand > abstaende[i - 1]))
  assert.ok(Math.abs(dreh.at(-1).zeit - dreh[0].zeit - 2.34) < 0.001)
  await warten(gewinn)
  await warten('Dein Guthaben: 220 Token')
  assert.match(await seite.getByRole('timer').innerText(), /^(12:00:00|11:59:5[0-9])$/)
  assert.equal(await drehknopf.isDisabled(), true)
  const toene = (await audio()).toene
  assert.deepEqual(toene.slice(20).map(({ frequenz }) => frequenz), gewinnfrequenzen)
  assert.ok(toene[20].zeit > dreh.at(-1).zeit)
  await button('Schließen').click()
  assert.equal((await audio()).geschlossen, 1)

  await radOeffnen()
  await seite.getByRole('checkbox', { name: 'Ton' }).uncheck()
  await drehknopf.click()
  await warten(gewinn)
  assert.equal((await audio()).kontexte, 1)
  assert.equal((await audio()).toene.length, 23)
  await button('Schließen').click()

  await seite.emulateMedia({ reducedMotion: 'reduce' })
  await radOeffnen()
  await drehknopf.click()
  await warten(gewinn)
  assert.deepEqual((await audio()).toene.slice(23).map(({ frequenz }) => frequenz), gewinnfrequenzen)
  await button('Schließen').click()

  await radOeffnen()
  drehantwort = 'fehler'
  await drehknopf.click()
  await warten('Die Buchung konnte nicht bestätigt werden. Bitte versuche es erneut.')
  assert.equal((await audio()).toene.length, 26)
  drehantwort = 'bereits-gedreht'
  await button('Erneut versuchen').click()
  await warten('Dein kostenloser Dreh wurde bereits genutzt.')
  assert.equal((await audio()).toene.length, 26)
  await button('Schließen').click()

  await seite.emulateMedia({ reducedMotion: 'no-preference' })
  await radOeffnen()
  drehantwort = 'gewinn'
  await drehknopf.click()
  await button('Das Rad dreht …').waitFor()
  await seite.waitForFunction(() => window.audioTest.toene.length === 46)
  const vorAbmeldung = await audio()
  await button('Abmelden').click()
  await button('Anmelden').waitFor()
  // Erst nach dem ursprünglichen Drehende ist ein verspäteter Gewinnton ausgeschlossen.
  await seite.waitForTimeout(2450)
  const nachAbmeldung = await audio()
  assert.equal(nachAbmeldung.geschlossen, vorAbmeldung.geschlossen + 1)
  assert.equal(nachAbmeldung.toene.length, vorAbmeldung.toene.length)
  const titel = seite.getByRole('heading', { name: 'Kostenlose Token verdienen' })
  await anmelden('video')
  await warten('Dein Guthaben: 0 Token')
  await titel.waitFor()
  assert.equal(await seite.getByRole('link', { name: 'Kostenlose Token verdienen', exact: true })
    .getAttribute('href'), '#kostenlose-token')
  assert.equal(await button('Werbevideo ansehen · 10 Token').isDisabled(), true)
  assert.equal(await button('Werbevideo und Glücksrad').isDisabled(), true)
  await warten('Alle 12 Stunden ist ein kostenloser Dreh möglich.')
  await warten('Videotext')
  await warten('10 Token nach bestätigter Wiedergabe · 15 Minuten Wartezeit')
  await warten('Zusätzlicher Glücksraddreh nach bestätigter Wiedergabe · 30 Minuten Wartezeit')
  async function youtubeOeffnen(name, ziel) {
    const link = seite.getByRole('link', { name, exact: true })
    assert.equal(await link.getAttribute('href'), ziel)
    const [tab] = await Promise.all([kontext.waitForEvent('page'), link.click()])
    await tab.waitForURL(ziel)
    await tab.close()
  }
  await youtubeOeffnen('Kanal abonnieren', youtubeKanal)
  await youtubeOeffnen('Video ansehen', youtubeVideo)
  await warten('Beide Angebote sind freiwillig und unabhängig von Tokenbelohnungen.')
  await warten('Dein Guthaben: 0 Token')
  assert.deepEqual(videoAbschnitte, [])
  assert.equal(videoDrehungen, 0)

  const video = seite.getByLabel('CHARWALI-Informationsvideo', { exact: true })
  await seite.waitForFunction(() => document.querySelector('video').readyState >= 1)
  assert.equal(await video.evaluate((medium) => medium.duration), 45)
  await video.evaluate(async (medium) => {
    medium.currentTime = 44.5
    await medium.play()
  })
  await seite.waitForFunction(() => document.querySelector('video').ended)
  assert.equal(await button('Zusätzlichen Dreh einlösen').count(), 0)
  assert.ok(videoAbschnitte.every((abschnitt) => abschnitt === 0))

  await video.evaluate(async (medium) => {
    medium.currentTime = 0
    await medium.play()
  })
  await button('Zusätzlichen Dreh einlösen').waitFor({ timeout: 55000 })
  assert.deepEqual(videoAbschnitte.filter(Boolean), [1, 2, 3, 4])
  assert.equal(videoDrehungen, 0)
  await seite.reload()
  await button('Zusätzlichen Dreh einlösen').click()
  // Der Bonus bleibt beim laufenden Tages-Countdown verfügbar.
  await button('Bonusdreh starten').click()
  await warten('Du hast 10 Token gewonnen. Der Gewinn wurde gutgeschrieben.')
  await warten('Dein Guthaben: 10 Token')
  assert.equal(videoDrehungen, 1)
  assert.equal(await seite.getByRole('link', { name: 'Kostenlose Token verdienen', exact: true }).count(), 0)
  await titel.waitFor()
  assert.equal(await button('Werbevideo und Glücksrad').isDisabled(), true)
  await seite.reload()
  await warten('Die Video-Belohnung wurde bereits eingelöst.')
  assert.equal(await button('Zusätzlichen Dreh einlösen').count(), 0)
  assert.equal(videoDrehungen, 1)
  await button('Glücksrad').click()
  await seite.getByRole('timer').waitFor()
  assert.equal(await drehknopf.isDisabled(), true)
  await warten('Ein kostenloser Dreh alle 12 Stunden. Jeder Dreh gewinnt.')
  buchung = new Date(Date.now() + 2000).toISOString()
  await seite.reload()
  await button('Glücksrad').click()
  await seite.getByRole('timer').waitFor()
  await warten('Nächster kostenloser Dreh jetzt verfügbar')
  assert.equal(await drehknopf.isEnabled(), true)
  console.log('Tokenbereich, Werbesperre, freiwilliger YouTube-Link, echtes Infovideo und Bonusdreh im Browser geprüft')
  assert.deepEqual(fehler, [])
  assert.deepEqual(fremdeAnfragen, [])
  console.log('Drehdauer, Tick-Tack, Abbremsen, Gewinnton, Stummschaltung, reduzierte Bewegung und Fehlerfälle geprüft')
} finally {
  await browser.close()
}
