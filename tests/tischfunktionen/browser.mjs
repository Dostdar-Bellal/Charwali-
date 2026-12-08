import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { createRequire } from 'node:module'

const { chromium, webkit, devices } = createRequire(import.meta.url)('playwright-core')
const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
assert.equal(api.hostname, '127.0.0.1')
assert.equal(app.hostname, '127.0.0.1')
const db = process.env.CHARWALI_TEST_DB_CONTAINER
const admin = process.env.CHARWALI_TEST_SERVICE_KEY
assert.match(db ?? '', /^charwali-(training|.*test.*)-db$/)
assert.ok(admin)
const sql = (query) => execFileSync('docker', [
  'exec', db, 'psql', '-X', '-q', '-U', 'postgres', '-d', process.env.CHARWALI_TEST_DB_NAME ?? 'postgres',
  '-v', 'ON_ERROR_STOP=1', '-At', '-c', query,
], { encoding: 'utf8' }).trim()
const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage', '--disable-background-timer-throttling'],
})
const safari = process.env.CHARWALI_TEST_WEBKIT ? await webkit.launch() : null
const suffix = randomUUID().slice(0, 6)
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click({ timeout: 20000 })
async function warte(test, beschreibung, zeit = 20000) {
  const bis = Date.now() + zeit
  while (Date.now() < bis) {
    const wert = await test()
    if (wert) return wert
    await new Promise((resolve) => setTimeout(resolve, 200))
  }
  throw new Error('Zeitlimit: ' + beschreibung)
}

async function spieler(nummer, geraet) {
  const email = `${randomUUID()}@example.com`
  const password = randomUUID()
  const response = await fetch(new URL('/auth/v1/admin/users', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${admin}`, apikey: admin, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password, role: 'authenticated', email_confirm: true }),
  })
  assert.ok(response.ok)
  const { id } = await response.json()
  assert.match(id, /^[0-9a-f-]{36}$/)
  sql(`insert into charwali_profile(id,spieler_name) values ('${id}','Tischtest ${nummer} ${suffix}');
    insert into spielstaende values ('${id}','{"token":200}',now())`)
  const context = await (geraet && safari ? safari : browser).newContext(geraet)
  const page = await context.newPage()
  const anmelden = async (url = app.href) => {
    await page.goto(url)
    await page.getByPlaceholder('Spielername').fill(`Tischtest ${nummer} ${suffix}`)
    await page.getByPlaceholder('E-Mail').fill(email)
    await page.getByPlaceholder('Passwort').fill(password)
    await klick(page, 'Anmelden')
    await page.waitForFunction(() => Object.keys(sessionStorage).some((key) =>
      key.endsWith('-auth-token') && JSON.parse(sessionStorage.getItem(key))?.access_token))
  }
  async function rpc(funktion, parameter) {
    const jwt = await page.evaluate(() => JSON.parse(sessionStorage.getItem(
      Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token')))).access_token)
    return fetch(new URL('/rest/v1/rpc/' + funktion, api), {
      method: 'POST', headers: { authorization: `Bearer ${jwt}`, 'content-type': 'application/json' },
      body: JSON.stringify(parameter),
    })
  }
  return { id, page, anmelden, rpc }
}
async function normalBeitreten(page, tisch, einsatz) {
  await page.getByRole('region', { name: `${einsatz} Token`, exact: true })
    .getByRole('button', { name: `Tisch ${tisch}-A`, exact: true }).click()
  await klick(page, 'Spiel betreten')
}
async function einladen(page, anzahl) {
  await klick(page, 'Freunde einladen')
  await page.getByLabel('Plätze für 5 Minuten reservieren').selectOption(String(anzahl))
  await klick(page, 'Einladung erstellen')
  const eingabe = page.getByLabel('Einladungslink', { exact: true })
  await eingabe.waitFor()
  const link = await eingabe.inputValue()
  const code = await page.getByLabel('Einladungscode', { exact: true }).inputValue()
  assert.equal(new URL(link).searchParams.get('tischeinladung'), code)
  assert.ok(await button(page, 'Link kopieren').isEnabled())
  return { code, link }
}

async function pruefeEinladungUndSortieren() {
  const tisch = 3
  const einsatz = 20
  const tischId = sql(`select id from charwali_tische where tisch_nummer=${tisch} and not wartung`)
  assert.match(tischId, /^[0-9a-f-]{36}$/)
  assert.equal(sql(`select count(*) from charwali_sitzplaetze where tisch_id='${tischId}' and spieler_id is not null`), '0')
  const [host, gast1, gast2, gast3, gast4] = await Promise.all([0, 1, 2, 3, 4].map((n) => spieler(n)))
  await host.anmelden()
  await normalBeitreten(host.page, tisch, einsatz)
  const { code, link } = await einladen(host.page, 3)
  assert.equal(sql(`select extract(epoch from (endet_am-clock_timestamp())) between 294 and 300
    from charwali_tischeinladungen where code='${code}'`), 't')
  await gast1.anmelden(link)
  await gast1.page.getByText('3 Plätze über diese Einladung verfügbar', { exact: true }).waitFor()
  await klick(gast1.page, 'Spiel betreten')
  await gast2.anmelden()
  await gast2.page.getByText('2 besetzt, 2 reserviert', { exact: true }).waitFor()
  assert.equal((await gast2.rpc('charwali_tisch_beitreten', { p_tisch_nummer: tisch })).ok, false)
  await gast2.page.getByLabel('Einladungscode für normale Spieltische', { exact: true }).fill(code)
  await klick(gast2.page, 'Einladung öffnen')
  await gast2.page.getByText('2 Plätze über diese Einladung verfügbar', { exact: true }).waitFor()
  await klick(gast2.page, 'Spiel betreten')
  await Promise.all([gast3.anmelden(), gast4.anmelden()])
  const anfragen = await Promise.all([gast3, gast4].map((gast) =>
    gast.rpc('charwali_tischeinladung_beitreten', { p_code: code })))
  assert.equal(anfragen.filter(({ ok }) => ok).length, 1)
  const sieg = anfragen[0].ok ? gast3 : gast4
  const abgewiesen = anfragen[0].ok ? gast4 : gast3
  await normalBeitreten(sieg.page, tisch, einsatz)
  const personen = [host, gast1, gast2, sieg]
  assert.equal(sql(`select count(distinct spieler_id) from charwali_sitzplaetze where tisch_id='${tischId}'`), '4')
  assert.equal(sql(`select offen from charwali_tischeinladungen where code='${code}'`), '0')
  assert.equal(sql(`select count(*) from charwali_einladung_einloesungen where code='${code}'`), '3')
  assert.equal(sql(`select sum((spielstand->>'token')::integer) from spielstaende where id in
    (${[...personen, abgewiesen].map(({ id }) => `'${id}'`).join(',')})`), '1000')
  assert.ok(await button(host.page, '4 Karten ziehen').isDisabled())
  await Promise.all(personen.map(({ page }) => klick(page, 'Bereit')))
  const stand = () => {
    const value = sql(`select row_to_json(s) from charwali_spiele s where tisch_id='${tischId}'`)
    return value ? JSON.parse(value) : null
  }
  do {
    const revision = stand()?.spielstatus.revision
    await klick(host.page, '4 Karten ziehen')
    await warte(() => stand()?.spielstatus.revision !== revision, 'Kartenziehung')
  } while (stand().phase === 'bereit')
  await klick(personen.find(({ id }) => id === stand().kartengeber_id).page, 'Karten verteilen')
  await warte(() => stand().phase === 'verteilen', 'Verteilung')
  const { sortier_start, sortier_ende, spielstatus: { handId } } = stand()
  assert.equal(Date.parse(sortier_ende) - Date.parse(sortier_start), 90000)
  const hand = (id) => JSON.parse(sql(`select row_to_json(h) from charwali_spieler_karten h
    where tisch_id='${tischId}' and spieler_id='${id}'`))

  // Zwei vollständige Packs an bewusst verschiedenen Positionen.
  await host.page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
  const karten = hand(host.id).karten
  for (const [pos, index] of [[1, 0], [3, 3]]) {
    for (const karte of karten.slice(index, index + 3)) {
      await host.page.locator('.eigene-hand').getByRole('button', {
        name: `${karte.name} ${karte.farbe}`, exact: true,
      }).dragTo(host.page.locator('.pack-feld').nth(pos))
    }
  }
  const entwurf = await warte(() => {
    const wert = hand(host.id).sortier_entwurf
    return wert[1].length === 3 && wert[3].length === 3 && wert
  }, 'Beide Packs serverseitig gesichert')
  await host.page.reload()
  await host.page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
  assert.equal(await host.page.locator('.pack-feld').nth(1).locator('.vorderseite').count(), 3)
  assert.equal(stand().sortier_ende, sortier_ende)
  assert.equal(stand().spielstatus.handId, handId)
  const zuFrueh = await gast1.rpc('charwali_spiel_aktion', {
    p_tisch_id: tischId, p_revision: null, p_aktion: 'sortierfrist_pruefen', p_argumente: { sortier_ende: 0 },
  })
  assert.ok(zuFrueh.ok)
  assert.equal(stand().phase, 'verteilen')
  await warte(() => stand().phase === 'runde', 'Serverseitige automatische Packfertigstellung', 100000)
  assert.ok(Date.now() >= Date.parse(sortier_ende))
  assert.deepEqual(hand(host.id).packs[1], entwurf[1])
  assert.deepEqual(hand(host.id).packs[3], entwurf[3])
  assert.ok(personen.every(({ id }) => hand(id).sortieren_fertig))
  assert.equal(stand().spielstatus.topf, 4 * einsatz)
  assert.equal(sql(`select sum((spielstand->>'token')::integer) from spielstaende where id in
    (${personen.map(({ id }) => `'${id}'`).join(',')})`), String(800 - 4 * einsatz))
  const zuSpaet = await gast1.rpc('charwali_spiel_aktion', {
    p_tisch_id: tischId, p_revision: null, p_aktion: 'packs_entwurf',
    p_argumente: { handId, packs: [[], [], [], []], sortier_ende: '2099-01-01' },
  })
  assert.equal((await zuSpaet.json()).erfolg, false)
  const ersterZug = personen.find(({ id }) => id === stand().spielstatus.aufdeckReihenfolge[0])
  await klick(ersterZug.page, 'Erste Karte aufdecken')
  await warte(() => stand().spielstatus.aufdeckPosition === 1, 'Erste Packaufdeckung')
  console.log('Einladung, Wettlauf um letzten Platz, Reload und reale 90-Sekunden-Serversortierung bestanden')
}

async function pruefeMusikUndAblauf() {
  const { page, anmelden, rpc, id } = await spieler(5, devices['iPhone 13'])
  await page.addInitScript(() => {
    window.lobbyQuellen = 0
    const aktiveQuellen = new WeakSet()
    const { start, stop } = AudioBufferSourceNode.prototype
    AudioBufferSourceNode.prototype.start = function (...args) {
      if (this.loop) { aktiveQuellen.add(this); window.lobbyQuellen++ }
      return start.apply(this, args)
    }
    AudioBufferSourceNode.prototype.stop = function (...args) {
      if (aktiveQuellen.delete(this)) window.lobbyQuellen--
      return stop.apply(this, args)
    }
  })
  const quellen = (n) => page.waitForFunction((zahl) => window.lobbyQuellen === zahl, n)
  await anmelden()
  await page.getByText('Möchtest du die Hintergrundmusik aktivieren?', { exact: true }).waitFor()
  assert.equal(await page.evaluate(() => window.lobbyQuellen), 0)
  await klick(page, 'Nein, danke')
  await page.reload()
  await klick(page, 'Hintergrundmusik einschalten')
  await quellen(1)
  await page.getByLabel('Lautstärke der Hintergrundmusik').fill('0.2')
  await page.waitForFunction((schluessel) => JSON.parse(localStorage.getItem(schluessel))?.lautstaerke === 0.2,
    `charwali-lobbymusik:${id}`)
  const video = page.getByLabel('CHARWALI-Informationsvideo', { exact: true })
  await video.evaluate((medium) => medium.play())
  await quellen(0)
  await video.evaluate((medium) => medium.pause())
  await quellen(1)
  await normalBeitreten(page, 4, 50)
  await button(page, 'Freunde einladen').waitFor()
  await quellen(0)
  const { code } = await einladen(page, 1)
  sql(`update charwali_tischeinladungen set endet_am=clock_timestamp()-interval '1 second' where code='${code}'`)
  const abgelaufen = await rpc('charwali_tischeinladung_anzeigen', { p_code: code })
  assert.deepEqual(await abgelaufen.json(), [])
  await klick(page, 'Tisch verlassen')
  await quellen(1)
  await klick(page, 'Hintergrundmusik ausschalten')
  await quellen(0)
  console.log('Musikzustimmung, Lautstärke, Video- und Tischpause, Fortsetzung und Einladungsablauf bestanden')
}

try {
  await Promise.all([pruefeEinladungUndSortieren(), pruefeMusikUndAblauf()])
} finally {
  await Promise.all([browser.close(), safari?.close()])
}
