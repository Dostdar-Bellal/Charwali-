import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { createRequire } from 'node:module'
import { vergleichePacks } from '../../src/spielregeln.js'

const { chromium } = createRequire(import.meta.url)('playwright-core')
const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
for (const url of [api, app]) assert.equal(url.hostname, '127.0.0.1')
const adminKey = process.env.CHARWALI_TEST_SERVICE_KEY
const db = process.env.CHARWALI_TEST_DB_CONTAINER
assert.ok(adminKey)
assert.ok(db)

const sql = (query) => execFileSync('docker', [
  'exec', db, 'psql', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query,
], { encoding: 'utf8' }).trim()

assert.equal(sql('select count(*) from charwali_sitzplaetze where spieler_id is not null'), '0')
assert.equal(sql('select count(*) from charwali_spiele'), '0')
assert.equal(sql('select count(*) from charwali_tische where not wartung'), '5')

const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage'],
})
const klick = (page, name) => page.getByRole('button', { name, exact: true }).click()
const beitreten = async (page, nummer, einsatz) => {
  await klick(page, `Tisch ${nummer} – ${einsatz} Token`)
  await klick(page, 'Spiel betreten')
  await page.getByText('Warte auf Mitspieler', { exact: true })
    .or(page.getByText('Der Spieltisch ist bereit', { exact: true }))
    .or(page.getByRole('heading', { name: 'Deine vier Packs' })).waitFor()
}

async function spielerAnmelden(sitz) {
  const email = `${randomUUID()}@example.com`
  const password = randomUUID()
  const response = await fetch(new URL('/auth/v1/admin/users', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${adminKey}`, apikey: adminKey, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password, email_confirm: true }),
  })
  assert.ok(response.ok, `Testkonto anlegen: HTTP ${response.status}`)
  const { id } = await response.json()
  assert.match(id, /^[0-9a-f-]{36}$/)
  sql(`insert into charwali_profile values ('${id}', 'Test ${sitz}');
       insert into spielstaende values ('${id}', '{"token":200}', now());`)
  const context = await browser.newContext()
  const page = await context.newPage()
  const anmelden = async (seite) => {
    await seite.goto(app.href)
    await seite.getByPlaceholder('E-Mail').fill(email)
    await seite.getByPlaceholder('Passwort').fill(password)
    await klick(seite, 'Anmelden')
    await seite.locator('#tischbelegung-1.gruen').waitFor()
  }
  await anmelden(page)
  return { id, page, context, anmelden }
}

const texte = ['Frei', '1/4', '2/4', '3/4', 'Besetzt']
const farben = ['gruen', 'gruen', 'gelb', 'gelb', 'rot']
async function belegungPruefen(page, nummer, anzahl) {
  const anzeige = page.locator(`#tischbelegung-${nummer}.${farben[anzahl]}`)
    .filter({ hasText: new RegExp(`^${texte[anzahl]}$`) })
  await anzeige.waitFor({ timeout: 8000 })
  const box = await anzeige.boundingBox()
  assert.ok(box && box.x >= 0 && box.x + box.width <= page.viewportSize().width)
  assert.notEqual(await anzeige.evaluate((el) => getComputedStyle(el).boxShadow), 'none')
}

try {
  const spieler = await Promise.all([1, 2, 3, 4].map(spielerAnmelden))
  const lobby = await spieler[0].context.newPage()
  await lobby.setViewportSize({ width: 360, height: 780 })
  // In der Beobachterseite muss jede Änderung auch ohne Polling erscheinen.
  await lobby.addInitScript(() => {
    const setIntervalOriginal = window.setInterval
    window.setInterval = (callback, delay, ...args) =>
      setIntervalOriginal(callback, delay === 2500 ? 86400000 : delay, ...args)
  })
  const abonnement = new Promise((resolve) => {
    lobby.on('websocket', (socket) => {
      if (!socket.url().includes('/realtime/v1/')) return
      socket.on('framereceived', ({ payload }) => {
        if (String(payload).includes('postgres_changes') && String(payload).includes('phx_reply')) resolve()
      })
    })
  })
  await spieler[0].anmelden(lobby)
  await Promise.race([abonnement, new Promise((_, reject) => {
    const timer = setTimeout(() => reject(new Error('Realtime-Abonnement fehlt')), 10000)
    timer.unref()
  })])
  assert.equal(await lobby.getByRole('heading', { name: 'CHARWALI SPIELEHALLE' })
    .evaluate((el) => getComputedStyle(el).color), 'rgb(245, 212, 119)')

  for (const [nummer, einsatz] of [[5, 100], [4, 50], [3, 20], [2, 10], [1, 5]]) {
    await belegungPruefen(lobby, nummer, 0)
    for (const [index, { page }] of spieler.entries()) {
      await beitreten(page, nummer, einsatz)
      await belegungPruefen(lobby, nummer, index + 1)
    }
    if (nummer !== 1) {
      for (const [index, { page }] of spieler.entries()) {
        await klick(page, 'Tisch verlassen')
        await belegungPruefen(lobby, nummer, 3 - index)
      }
    }
    console.log(`Tisch ${nummer}: alle Belegungsstufen per Realtime bei 360 px`)
  }

  for (const { page } of spieler) await klick(page, 'Bereit')
  const erster = spieler[0].page
  const getSpiel = () => JSON.parse(sql(`select row_to_json(s) from charwali_spiele s
    join charwali_tische t on t.id=s.tisch_id where t.tisch_nummer=1`) || 'null')
  do {
    const antwort = erster.waitForResponse((response) =>
      response.url().endsWith('/rpc/charwali_spiel_aktion') && response.request().postDataJSON().p_aktion === 'ziehen')
    await klick(erster, '4 Karten ziehen')
    assert.equal((await (await antwort).json()).erfolg, true)
  } while (getSpiel().phase === 'bereit')
  await erster.getByRole('heading', { name: 'Gezogene Karten' }).waitFor()
  assert.equal(await erster.getByRole('heading', { name: 'Gezogene Karten' })
    .evaluate((el) => getComputedStyle(el).color), 'rgb(245, 212, 119)')
  const geber = spieler.find(({ id }) => id === getSpiel().kartengeber_id).page
  await geber.getByText('Spielgebühr: 5 %', { exact: true }).waitFor()
  await klick(geber, 'Karten verteilen')
  const { tisch_id: tischId, sortier_ende: ende, spielstatus: { handId } } = getSpiel()
  const uhr = (page) => page.locator('.sortier-countdown strong')
  const datenstand = () => sql(`select
    (select jsonb_agg(spielstand order by id) from spielstaende where id in
      (${spieler.map(({ id }) => `'${id}'`).join(',')}))::text,
    (select jsonb_agg(karten order by spieler_id) from charwali_spieler_karten where tisch_id='${tischId}')::text`)
  for (const { page } of spieler) await uhr(page).waitFor()
  const stand = datenstand()
  assert.ok(stand.includes('"token": 195'))
  assert.equal(getSpiel().spielstatus.topf, 20)

  await new Promise((resolve) => setTimeout(resolve, 6000))
  const [reload, wiedereintritt] = spieler
  await reload.page.reload()
  await uhr(reload.page).waitFor()
  await wiedereintritt.page.evaluate((id) => sessionStorage.removeItem(`charwali-tisch:${id}`), wiedereintritt.id)
  await wiedereintritt.page.reload()
  await beitreten(wiedereintritt.page, 1, 5)
  await uhr(wiedereintritt.page).waitFor()
  for (const { page } of spieler) {
    const erwarteteZeit = Math.max(0, Math.ceil((Date.parse(ende) - Date.now()) / 1000))
    assert.ok(Math.abs(Number(await uhr(page).textContent()) - erwarteteZeit) <= 2)
  }
  assert.equal(datenstand(), stand)
  assert.equal(getSpiel().sortier_ende, ende)
  assert.equal(getSpiel().spielstatus.handId, handId)
  assert.equal(getSpiel().spielstatus.topf, 20)

  for (const { page } of spieler) {
    await page.getByText('Du kannst weitersortieren.', { exact: true }).waitFor({ timeout: 100000 })
    assert.equal(await uhr(page).textContent(), '0')
  }
  for (const { id, page } of spieler) {
    const karten = JSON.parse(sql(`select karten from charwali_spieler_karten
      where tisch_id='${tischId}' and spieler_id='${id}'`))
    const packs = Array.from({ length: 4 }, (_, n) => karten.slice(n * 3, n * 3 + 3))
    packs.sort((a, b) => vergleichePacks(b, a))
    for (const [index, pack] of packs.entries()) {
      for (const karte of pack) {
        await page.locator('.eigene-hand').getByRole('button',
          { name: `${karte.name} ${karte.farbe}`, exact: true }).dragTo(page.locator('.pack-feld').nth(index))
      }
    }
    await klick(page, 'Letzte Karte ablegen')
    const antwort = page.waitForResponse((response) =>
      response.url().endsWith('/rpc/charwali_spiel_aktion') && response.request().postDataJSON().p_aktion === 'packs_speichern')
    await klick(page, 'Runden starten')
    assert.equal((await (await antwort).json()).erfolg, true)
  }
  assert.equal(getSpiel().phase, 'runde')
  assert.equal(datenstand(), stand)
  console.log('Tisch 1: Reload, Wiedereinstieg und Serversortierung nach 90 Sekunden geprüft')
} finally {
  await browser.close()
}
