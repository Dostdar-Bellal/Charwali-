import assert from 'node:assert/strict'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { chromium, devices, webkit } from 'playwright-core'

const app = new URL(process.env.CHARWALI_TEST_APP ?? 'http://127.0.0.1:4173')
const api = new URL(process.env.CHARWALI_TEST_API ?? app.origin)
for (const url of [app, api]) assert.equal(url.hostname, '127.0.0.1')

const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
})
const safari = process.env.CHARWALI_TEST_WEBKIT ? await webkit.launch() : null
const tisch = { id: '00000000-0000-4000-8000-000000000010', tisch_nummer: 1, einsatz: 5 }
const ids = [1, 2, 3, 4].map((n) => '00000000-0000-4000-8000-00000000000' + n)
const namen = ['عبدالرحمن بازیکن شاروالی', 'MaximilianAlexanderTestspieler', 'Zoë Testspielerin', 'José Tisch']
const sitze = ids.map((spieler_id, i) => ({
  tisch_id: tisch.id, platz_nummer: i + 1, spieler_id, spieler_name: namen[i], bereit: true,
}))
const karten = Array.from({ length: 13 }, (_, i) => ({
  id: 's-' + i, name: String(i + 2), rang: i + 2, farbe: 'Pik', symbol: '♠', rot: false,
}))
const appFehler = []
const button = (page, name) => page.getByRole('button', { name, exact: true })
const zeit = (abstand = 0) => new Date(Date.now() + abstand).toISOString()

async function sitzung(kontext, { admin = false, amTisch = false, lobbyTische, mitKommunikation = false } = {}) {
  const spiel = {
    phase: mitKommunikation ? 'bereit' : 'verteilen', kartengeber_id: ids[1], sortier_ende: zeit(180000),
    spielstatus: { handId: '00000000-0000-4000-8000-000000000020', revision: 1, topf: 20 },
  }
  let anzeigen = []
  const aktionen = []
  const kommunikation = []
  const nachrichtEmpfangen = (nachricht, { art = 'chat', spieler = 1 } = {}) => {
    kommunikation.push({ id: String(kommunikation.length + 1), spieler_id: ids[spieler],
      spieler_name: namen[spieler], land_code: 'AF', art, nachricht, erstellt_am: zeit() })
  }
  let feedbackStatus = 'offen'
  const fremdeAPI = []
  const user = { id: ids[0], email: 'lokal@example.com', aud: 'authenticated', user_metadata: {} }
  await kontext.addInitScript(({ user, amTisch, tischId }) => {
    sessionStorage.setItem('sb-127-auth-token', JSON.stringify({
      user, access_token: 'lokal-test', refresh_token: 'lokal-test',
      token_type: 'bearer', expires_at: Math.floor(Date.now()/1000) + 3600,
    }))
    if (amTisch) sessionStorage.setItem('charwali-tisch:' + user.id, tischId)
  }, { user, amTisch, tischId: tisch.id })
  await kontext.route('https://example.com/anzeige.svg', (route) => route.fulfill({
    contentType: 'image/svg+xml',
    body: '<svg xmlns="http://www.w3.org/2000/svg" width="60" height="60"><rect width="60" height="60" fill="gold"/></svg>',
  }))
  await kontext.route(api.origin + '/rest/v1/**', (route) => {
    const anfrage = route.request()
    const { pathname } = new URL(anfrage.url())
    const headers = {
      'access-control-allow-origin': app.origin,
      'access-control-allow-methods': 'GET, POST, PATCH, OPTIONS',
      'access-control-allow-headers': anfrage.headers()['access-control-request-headers'] ?? '*',
    }
    if (anfrage.method() === 'OPTIONS') return route.fulfill({ status: 204, headers })
    const antwort = (json) => route.fulfill({ json, headers })
    switch (pathname) {
      case '/rest/v1/rpc/charwali_lobby_tische':
        return antwort(lobbyTische?.() ?? [{ ...tisch, gruppenplatz: 1, eigener_sitz: amTisch, besetzt: amTisch ? 4 : 0,
          reserviert: 0, vollstaendig_frei: !amTisch }])
      case '/rest/v1/charwali_sitzplaetze': return antwort(amTisch ? sitze : [])
      case '/rest/v1/charwali_spiele': return antwort(spiel)
      case '/rest/v1/charwali_spieler_karten': return antwort({ karten, sortier_entwurf: [[], [], [], []] })
      case '/rest/v1/charwali_profile': return antwort({ spieler_name: namen[0], land_code: 'DE' })
      case '/rest/v1/spielstaende': return antwort({ spielstand: { token: 100 } })
      case '/rest/v1/rpc/charwali_training': return antwort({ rest: 10 })
      case '/rest/v1/rpc/charwali_tischbelegung': return antwort([{ tisch_id: tisch.id, serverzeit: zeit() }])
      case '/rest/v1/rpc/charwali_tisch_vorschau_aktualisieren': return antwort(null)
      case '/rest/v1/rpc/charwali_tischlaender': return antwort([])
      case '/rest/v1/rpc/charwali_tischkommunikation_lesen':
        return antwort({ offen: spiel.phase === 'bereit', serverzeit: zeit(), nachrichten: kommunikation })
      case '/rest/v1/rpc/charwali_tischkommunikation_senden': {
        const { p_art, p_nachricht } = anfrage.postDataJSON()
        nachrichtEmpfangen(p_nachricht, { art: p_art, spieler: 0 })
        return antwort(null)
      }
      case '/rest/v1/rpc/charwali_tischkommunikation_melden':
      case '/rest/v1/rpc/charwali_feedback_senden':
        aktionen.push(anfrage.postDataJSON())
        return antwort(null)
      case '/rest/v1/rpc/charwali_feedback_admin':
        return antwort([{ id: '1', erstellt_am: zeit(), spieler_name: namen[1], kategorie: 'vorschlag',
          nachricht: 'پیشنهاد', status: feedbackStatus }])
      case '/rest/v1/rpc/charwali_feedback_status':
        feedbackStatus = anfrage.postDataJSON().p_status
        return antwort(null)
      case '/rest/v1/rpc/charwali_ist_administrator': return antwort(admin)
      case '/rest/v1/rpc/charwali_administration':
        return antwort({
          tische: Array.from({ length: 6 }, (_, i) => ({ nummer: i + 1, einnahmen: { gesamt: i }, spiele: 0 })),
          einnahmen: { gesamt: 15 }, spiele: 0, buchungenAnzahl: 0, buchungen: [],
        })
      case '/rest/v1/rpc/charwali_infovideo_status': return antwort({ abschnitt: 0, gewinn: null })
      case '/rest/v1/rpc/charwali_spiel_aktion':
        aktionen.push(anfrage.postDataJSON().p_aktion)
        return antwort({ erfolg: true })
      case '/rest/v1/charwali_lobby_anzeigen':
        return antwort(anzeigen.filter((a) => a.aktiv && a.beginn <= zeit() && a.ende > zeit()))
      case '/rest/v1/charwali_anzeigen': {
        if (anfrage.method() === 'GET') return antwort(anzeigen)
        const id = 'anzeige-1'
        const anzeige = { ...anfrage.postDataJSON(), id }
        anzeigen = [anzeige]
        return antwort(anzeige)
      }
      default:
        fremdeAPI.push(pathname)
        return route.fulfill({ status: 404 })
    }
  })
  const page = await kontext.newPage()
  page.on('pageerror', (error) => appFehler.push(error.message))
  await page.goto(app.href)
  return { page, spiel, aktionen, fremdeAPI, nachrichtEmpfangen }
}

async function sichtbarkeit(page, selektor) {
  const fehler = await page.locator(selektor).evaluateAll((elemente) => elemente.flatMap((element) => {
    const rechteck = element.getBoundingClientRect()
    const abgeschnitten = rechteck.left < -1 || rechteck.right > innerWidth + 1
    const zuKlein = element.matches('button.spielkarte') && (rechteck.width < 43 || rechteck.height < 44)
    return abgeschnitten || zuKlein ? [element.className] : []
  }))
  assert.deepEqual(fehler, [])
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1))
}

try {
  const basis = [5, 10, 20, 50, 100].map((einsatz, i) => ({
    ...tisch, id: `test-tisch-${i}`, tisch_nummer: i + 1, einsatz, gruppenplatz: 1,
    besetzt: i === 0 ? 1 : 0, reserviert: 0, vollstaendig_frei: i !== 0,
  }))
  const zusatz = {
    ...basis[0], id: 'test-tisch-zusatz', tisch_nummer: 6, gruppenplatz: 2,
    besetzt: 0, vollstaendig_frei: true,
  }
  for (const breite of [320, 390, 844, 1440]) {
    const layout = await browser.newContext({ viewport: { width: breite, height: 900 }, serviceWorkers: 'block' })
    let zeilen = [...basis, zusatz]
    const { page: lobby } = await sitzung(layout, { lobbyTische: () => zeilen })
    const gruppen = lobby.getByRole('region', { name: /^(5|10|20|50|100) Token$/ })
    const tischB = button(lobby, 'Tisch 1-B')
    await tischB.waitFor()
    assert.deepEqual(await gruppen.getByRole('heading', { level: 4 }).allTextContents(),
      ['5 Token', '10 Token', '20 Token', '50 Token', '100 Token'])
    const fuenf = lobby.getByRole('region', { name: '5 Token', exact: true })
    assert.deepEqual(await fuenf.getByRole('button').allTextContents(), ['Tisch 1-A', 'Tisch 1-B'])
    await sichtbarkeit(lobby, '.lobby-einsatzgruppe, .lobby-einsatzgruppe button, .tischbelegung')
    const boxA = await gruppen.nth(0).boundingBox()
    const boxB = await gruppen.nth(1).boundingBox()
    if (breite <= 390) assert.equal(boxA.x, boxB.x)
    if (breite === 1440) assert.ok(boxA.x < boxB.x)

    if (breite === 390) {
      zeilen = basis.map((eintrag) => ({ ...eintrag, besetzt: 0, vollstaendig_frei: true }))
      await tischB.waitFor({ state: 'detached', timeout: 8000 })
      zeilen = [...basis, zusatz]
      await tischB.waitFor({ timeout: 8000 })
    }
    await tischB.click()
    await lobby.getByRole('heading', { name: 'Tisch 1-B', exact: true }).waitFor()
    await layout.close()
  }
  console.log('PASS fünf geordnete Einsatzgruppen, Tischwechsel und Lobby-Aktualisierung bei 320/390/844/1440 px')

  const chatKontext = await browser.newContext({ viewport: { width: 390, height: 844 }, serviceWorkers: 'block' })
  await chatKontext.addInitScript(() => {
    window.chatToene = 0
    const { start } = OscillatorNode.prototype
    OscillatorNode.prototype.start = function (...args) {
      if (this.frequency.value === 920) window.chatToene++
      return start.apply(this, args)
    }
  })
  const { page: chat, spiel: chatSpiel, aktionen: chatAktionen, nachrichtEmpfangen } = await sitzung(chatKontext, {
    amTisch: true, mitKommunikation: true,
  })
  await button(chat, 'Tischchat').click()
  const tischchat = chat.getByRole('region', { name: 'Tischkommunikation' })
  await tischchat.getByRole('textbox', { name: 'Nachricht', exact: true }).fill('سلام، خوش آمدید! مرحبًا')
  await button(chat, 'Senden').click()
  await tischchat.getByText('سلام، خوش آمدید! مرحبًا', { exact: true }).waitFor()
  assert.equal(await tischchat.getByText('سلام، خوش آمدید! مرحبًا', { exact: true }).getAttribute('dir'), 'auto')
  await tischchat.getByText('Afghanistan', { exact: true }).waitFor()
  const spielfeld = await chat.locator('.tisch').boundingBox()
  assert.ok((await tischchat.boundingBox()).y >= spielfeld.y + spielfeld.height - 1)
  const schalter = button(chat, 'Tischchat')
  const zaehler = tischchat.locator('.tischchat-zaehler')
  const verlauf = tischchat.getByRole('list', { name: 'Nachrichten' })
  const tonergebnis = () => chat.evaluate(() => window.chatToene)
  const zaehlerPruefen = (anzahl) => zaehler.filter({ hasText: new RegExp('^' + anzahl + '$') }).waitFor()

  assert.equal(await tonergebnis(), 0)
  await schalter.click()
  // Eigene gesendete Smileys erscheinen am eigenen Namen, ohne Badge oder Ton.
  await button(chat, 'Daumen hoch').click()
  await chat.locator('.spieler h3 .tisch-smiley').filter({ hasText: '👍' }).waitFor()
  assert.equal(await zaehler.count(), 0)
  assert.equal(await tonergebnis(), 0)

  nachrichtEmpfangen('Neue Nachricht')
  nachrichtEmpfangen('👏', { art: 'smiley' })
  await zaehlerPruefen(2)
  await chat.waitForFunction(() => window.chatToene === 1)
  assert.equal(await schalter.evaluate((n) => getComputedStyle(n).backgroundColor), 'rgb(19, 100, 55)')
  assert.equal(await zaehler.evaluate((n) => getComputedStyle(n).backgroundColor), 'rgb(181, 30, 52)')
  const reaktion = chat.locator('.spieler h3 .tisch-smiley').filter({ hasText: '👏' })
  await reaktion.waitFor()
  assert.equal(await reaktion.evaluate((n) => n.previousElementSibling.className), 'spielername')
  await sichtbarkeit(chat, '.tisch-smiley, .tischchat-zaehler')
  const erschienen = Date.now()
  await reaktion.waitFor({ state: 'detached', timeout: 6500 })
  assert.ok(Date.now() - erschienen >= 4400)
  assert.equal(await zaehler.textContent(), '2')
  assert.equal(await tonergebnis(), 1)
  await schalter.click()
  assert.equal(await zaehler.count(), 0)
  assert.equal(await schalter.evaluate((n) => n.classList.contains('tischchat-ungelesen')), false)
  await verlauf.locator('.tischchat-smiley').filter({ hasText: '👏' }).waitFor()

  const stumm = tischchat.getByRole('button', { name: /MaximilianAlexanderTestspieler stummschalten/ })
  const wiederAnzeigen = tischchat.getByRole('button', { name: /MaximilianAlexanderTestspieler wieder anzeigen/ })
  await stumm.click()
  assert.equal(await verlauf.getByText('Neue Nachricht', { exact: true }).count(), 0)
  await schalter.click()
  nachrichtEmpfangen('Stummgeschaltete Nachricht')
  nachrichtEmpfangen('😢', { art: 'smiley' })
  nachrichtEmpfangen('Erlaubte Nachricht', { spieler: 2 })
  await zaehlerPruefen(1)
  await chat.waitForFunction(() => window.chatToene === 2)
  assert.equal(await chat.locator('.spieler h3 .tisch-smiley').filter({ hasText: '😢' }).count(), 0)
  await schalter.click()
  assert.equal(await verlauf.getByText('Stummgeschaltete Nachricht').count(), 0)
  await wiederAnzeigen.click()
  await verlauf.getByText('Stummgeschaltete Nachricht').waitFor()
  await schalter.click()
  assert.equal(await zaehler.count(), 0)
  assert.equal(await tonergebnis(), 2)

  await schalter.click()
  await tischchat.getByRole('checkbox', { name: 'Benachrichtigungston' }).uncheck()
  await schalter.click()
  nachrichtEmpfangen('Nachricht bei ausgeschaltetem Ton')
  await zaehlerPruefen(1)
  assert.equal(await tonergebnis(), 2)
  await schalter.click()
  await verlauf.locator('li').filter({ hasText: 'Neue Nachricht' }).getByRole('button', { name: 'Melden', exact: true }).click()
  await button(chat, 'Meldung senden').click()
  await tischchat.getByText('Die Nachricht wurde der Administration gemeldet.').waitFor()
  assert.equal(chatAktionen[0].p_nachricht, '3')
  await schalter.click()
  assert.equal(await tischchat.getByRole('textbox', { name: 'Nachricht', exact: true }).isVisible(), false)

  chatSpiel.phase = 'runde'
  await schalter.click()
  await tischchat.getByRole('checkbox', { name: 'Benachrichtigungston' }).check()
  await tischchat.getByText('Chat und Smileys sind zwischen den Händen verfügbar.').waitFor()
  assert.equal(await button(chat, 'Daumen hoch').count(), 0)
  assert.equal(await zaehler.count(), 0)
  chatSpiel.phase = 'bereit'
  await verlauf.getByText('Nachricht bei ausgeschaltetem Ton').waitFor()
  await schalter.click()
  assert.equal(await zaehler.count(), 0)
  assert.equal(await tonergebnis(), 2)
  await chatKontext.close()
  console.log('PASS Tischchat, Unicode, Flagge, Zähler, Ton, Fünf-Sekunden-Smiley, Verlauf, Stummschalten, Melden und Spielsperre')

  const feedbackKontext = await browser.newContext({ viewport: { width: 390, height: 844 }, serviceWorkers: 'block' })
  const { page: feedback, aktionen: feedbackAktionen } = await sitzung(feedbackKontext, { admin: true })
  assert.equal(await button(feedback, 'Tischchat').count(), 0)
  await button(feedback, 'Lob, Kritik und Vorschläge').click()
  await feedback.getByLabel('Kategorie').selectOption('vorschlag')
  await feedback.getByLabel('Nachricht').fill('پیشنهاد')
  await button(feedback, 'Nachricht senden').click()
  await feedback.getByText('Deine Nachricht wurde an die Administration gesendet.').waitFor()
  assert.deepEqual(feedbackAktionen, [{ p_kategorie: 'vorschlag', p_nachricht: 'پیشنهاد' }])
  await button(feedback, 'Administration').click()
  await feedback.getByRole('cell', { name: 'پیشنهاد', exact: true }).waitFor()
  const bearbeiten = feedback.getByLabel('Bearbeitungsstatus für Rückmeldung 1')
  await bearbeiten.selectOption('erledigt')
  await feedback.getByText('Status gespeichert.').waitFor()
  assert.equal(await bearbeiten.inputValue(), 'erledigt')
  await feedbackKontext.close()
  console.log('PASS privates Lobby-Feedback und Bearbeitungsstatus')

  const kontext = await browser.newContext({ ...devices['Pixel 7'], serviceWorkers: 'block' })
  const { page, fremdeAPI } = await sitzung(kontext, { admin: true })
  await button(page, 'Administration').click()
  const einnahmen = page.getByRole('region', { name: 'Einnahmen je Tisch' })
  await einnahmen.getByRole('rowheader', { name: 'Tisch 6', exact: true }).waitFor()
  assert.equal(await einnahmen.getByRole('rowheader').count(), 7)
  console.log('PASS Gebührenübersicht zeigt Tisch 6')
  await page.getByText('Bezahlte Werbepartner verwalten').click()
  await page.getByLabel('Name des Werbepartners').fill('Testpartner')
  await page.getByLabel('HTTPS-Adresse der Medien-Datei').fill('https://example.com/anzeige.svg')
  await page.getByLabel('YouTube-Kanal oder Internetseite (freiwillig)').fill('https://www.youtube.com/@Testpartner')
  await page.getByLabel('Beginn der Werbelaufzeit').fill('2020-01-01T10:00')
  await page.getByLabel('Ende der Werbelaufzeit').fill('2099-01-01T10:00')
  await page.getByLabel('Anzeige aktivieren').check()
  await button(page, 'Anzeige speichern').click()
  const anzeige = page.locator('.lobby-anzeigen article')
  await anzeige.getByText('Anzeige', { exact: true }).waitFor()
  assert.equal(await anzeige.getByRole('link').getAttribute('rel'), 'noopener noreferrer')
  await anzeige.getByRole('img').evaluate((bild) => bild.decode())
  await sichtbarkeit(page, '.anzeigen-verwaltung input, .lobby-anzeigen img, .charwali button')
  await page.getByLabel('Kampagne').selectOption('anzeige-1')
  await page.getByLabel('Medienart').selectOption('video')
  await page.getByLabel('HTTPS-Adresse der Medien-Datei').fill('https://example.com/spot.mp4')
  await page.getByLabel('YouTube-Kanal oder Internetseite (freiwillig)').fill('')
  await button(page, 'Anzeige speichern').click()
  const video = anzeige.locator('video')
  await video.waitFor()
  assert.equal(await video.getAttribute('preload'), 'none')
  assert.equal(await video.getAttribute('autoplay'), null)
  assert.equal(await anzeige.getByRole('link').count(), 0)
  await page.getByLabel('Kampagne').selectOption('anzeige-1')
  await page.getByLabel('Anzeige aktivieren').uncheck()
  await button(page, 'Anzeige speichern').click()
  await anzeige.waitFor({ state: 'detached' })
  assert.ok(await button(page, 'Werbevideo ansehen · 10 Token').isDisabled())
  assert.ok(await button(page, 'Werbevideo und Glücksrad').isDisabled())
  assert.ok(await page.getByText('Dein Guthaben: 100 Token', { exact: true }).isVisible())
  assert.deepEqual(fremdeAPI, [])
  await kontext.close()
  console.log('PASS Anzeigenverwaltung, HTTPS-Medium, Kennzeichnung und Sperre der Werbebelohnungen')

  const profile = [
    ['Android', devices['Pixel 7'], browser],
    ['Kompaktes Smartphone', { ...devices['iPhone SE'], viewport: { width: 320, height: 568 } }, safari ?? browser],
    ['iPhone', devices['iPhone 13'], safari ?? browser],
    ['Tablet', devices['iPad (gen 7)'], safari ?? browser],
    ['Windows', { viewport: { width: 1366, height: 768 } }, browser],
    ['Mac', { viewport: { width: 1440, height: 900 } }, safari ?? browser],
  ]
  for (const [name, geraet, engine] of profile) {
    for (const quer of [false, true]) {
      const masse = geraet.viewport
      const breite = quer ? Math.max(masse.width, masse.height) : Math.min(masse.width, masse.height)
      const hoehe = quer ? Math.min(masse.width, masse.height) : Math.max(masse.width, masse.height)
      const kontext = await engine.newContext({ ...geraet, serviceWorkers: 'block', viewport: { width: breite, height: hoehe },
        ...(geraet.screen ? { screen: { width: breite, height: hoehe } } : {}) })
      const { page, spiel, aktionen, fremdeAPI } = await sitzung(kontext, { amTisch: true })
      const hand = page.locator('.eigene-hand')
      try {
        await hand.locator('button').first().waitFor({ timeout: 10000 })
      } catch (error) {
        console.log(name, breite, hoehe, appFehler, fremdeAPI)
        console.log((await page.locator('body').innerText()).slice(0, 2500))
        throw error
      }
      assert.equal(await hand.locator('button').count(), 13)
      assert.equal(await page.locator('.tisch .spieler h3').count(), 4)
      await page.locator('.sortier-countdown').waitFor()
      await sichtbarkeit(page, '.tisch .spielkarte, .tisch .spieler h3, .tisch .sortier-countdown, .charwali button')
      assert.equal(await hand.getByLabel('Karten beim Antippen ablegen in').inputValue(), '')
      await hand.getByLabel('Karten beim Antippen ablegen in').selectOption('2')
      const karte = hand.locator('button').first()
      if (geraet.hasTouch) await karte.tap()
      else await karte.press('Enter')
      const pack = page.locator('.pack-feld').nth(2)
      await pack.locator('button.spielkarte').waitFor()
      await pack.locator('button.spielkarte').click()
      assert.equal(await hand.locator('button').count(), 13)
      if (!geraet.hasTouch) {
        await hand.locator('button').first().dragTo(pack.getByText('Karten hier ablegen'))
        await pack.locator('button.spielkarte').waitFor()
        await pack.locator('button.spielkarte').click()
      }

      spiel.phase = 'runde'
      spiel.spielstatus.aufdeckReihenfolge = ids
      spiel.spielstatus.aufdeckenBis = zeit(15000)
      spiel.spielstatus.aktuelleAufdeckungen = [{ spielerId: ids[2], karten: karten.slice(0, 3) }]
      await page.getByRole('timer', { name: /Aufdecken:/ }).waitFor()
      await sichtbarkeit(page, '.tisch .spielkarte, .tisch .spieler h3, .aufdeckuhr, .charwali button')
      assert.equal(await page.locator('.spieler .spielkarte').count(), 12)
      const anfrage = page.waitForResponse((response) =>
        response.url().endsWith('/rpc/charwali_spiel_aktion') &&
        response.request().postDataJSON().p_aktion === 'aufdecken')
      await button(page, 'Erste Karte aufdecken').click()
      assert.ok((await anfrage).ok())
      assert.ok(aktionen.includes('aufdecken'))
      assert.deepEqual(fremdeAPI, [])
      await kontext.close()
      console.log('PASS', name, quer ? 'Querformat' : 'Hochformat', engine.browserType().name(), breite, hoehe)
    }
  }

  const profilOrdner = await mkdtemp(join(tmpdir(), 'charwali-pwa-'))
  let pwa
  try {
    pwa = await chromium.launchPersistentContext(profilOrdner, {
      executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
    })
    const pagePwa = await pwa.newPage()
    await pagePwa.goto(app.href)
    await pagePwa.evaluate(() => navigator.serviceWorker.ready.then(() => null))
    await pagePwa.waitForFunction(() => navigator.serviceWorker.controller !== null)
    const cdp = await pwa.newCDPSession(pagePwa)
    const { installabilityErrors } = await cdp.send('Page.getInstallabilityErrors')
    assert.deepEqual(installabilityErrors, [])
    const manifest = await (await pagePwa.request.get(new URL('/manifest.webmanifest', app).href)).json()
    assert.equal(manifest.display, 'standalone')
    assert.equal(manifest.name, 'CHARWALI')
    for (const { src, sizes } of manifest.icons) {
      const datei = await pagePwa.request.get(new URL(src, app).href)
      assert.ok(datei.ok())
      const bild = await datei.body()
      assert.equal(bild.readUInt32BE(16) + 'x' + bild.readUInt32BE(20), sizes)
    }
    await pwa.setOffline(true)
    await pagePwa.reload()
    await pagePwa.getByText('Für das Spiel brauchst du eine Internetverbindung.').waitFor()
    assert.deepEqual(appFehler, [])
    console.log('PASS PWA-Manifest, Installierbarkeit, Service Worker und Offline-Hinweis')
  } finally {
    await pwa?.close()
    await rm(profilOrdner, { recursive: true, force: true })
  }
} finally {
  await safari?.close()
  await browser.close()
}
