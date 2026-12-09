import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createRequire } from 'node:module'
import { vergleichePacks } from '../../src/spielregeln.js'

const { chromium } = createRequire(import.meta.url)('playwright-core')
const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
for (const url of [api, app]) {
  assert.equal(url.hostname, '127.0.0.1', 'Dieser Test benötigt eine isolierte lokale Umgebung.')
}
const adminKey = process.env.CHARWALI_TEST_SERVICE_KEY
assert.ok(adminKey)
const db = process.env.CHARWALI_TEST_DB_CONTAINER
assert.ok(db)
const sql = (query) => execFileSync('docker', [
  'exec', db, 'psql', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query,
], { encoding: 'utf8' }).trim()
const tableId = sql("select id from charwali_tische where tisch_nummer=3 and einsatz=20")
assert.match(tableId, /^[0-9a-f-]{36}$/)
assert.equal(sql('select count(*) from spielstaende'), '0', 'Der Test erwartet einen frischen Testbestand.')
const quotes = (text) => "'" + String(text).replaceAll("'", "''") + "'"
const spiel = () => JSON.parse(sql(
  `select row_to_json(s) from charwali_spiele s where tisch_id='${tableId}'`,
))
const geld = (guthaben, topf, gebuehren, gesamt = 400) => {
  const values = sql(`select
    (select sum((spielstand->>'token')::integer) from spielstaende),
    (select coalesce(sum((spielstatus->>'topf')::integer),0) from charwali_spiele),
    (select coalesce(sum(gebuehr),0) from charwali_gebuehrenbuchungen)`)
    .split('|').map(Number)
  assert.deepEqual(values, [guthaben, topf, gebuehren])
  assert.equal(values.reduce((sum, amount) => sum + amount), gesamt)
}
const warteAuf = async (test, beschreibung) => {
  const bis = Date.now() + 20000
  while (Date.now() < bis) {
    if (await test()) return
    await new Promise((resolve) => setTimeout(resolve, 100))
  }
  throw new Error('Zeitlimit: ' + beschreibung)
}
const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage'],
})
const spieler = []
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click({ timeout: 20000 })
const alleSehen = async (locator) => Promise.all(spieler.map(({ page }) =>
  locator(page).waitFor({ state: 'visible', timeout: 15000 }),
))
const pageFuer = (id) => {
  const eintrag = spieler.find((person) => person.id === id)
  assert.ok(eintrag, 'Kein Testspieler für ' + id)
  return eintrag.page
}

function teilePacks(karten, vierling) {
  if (vierling) {
    const nachRang = new Map()
    for (const karte of karten) {
      nachRang.set(karte.rang, [...(nachRang.get(karte.rang) ?? []), karte])
    }
    const quad = [...nachRang.values()].find((gruppe) => gruppe.length === 4)
    assert.ok(quad)
    return [quad]
  }
  const packs = Array.from({ length: 4 }, (_, n) => karten.slice(n * 3, n * 3 + 3))
  return packs.sort((a, b) => vergleichePacks(b, a))
}

async function verteile(vierlingSpieler, nachWechsel = false) {
  const vor = spiel()
  await klick(pageFuer(vor.kartengeber_id), 'Karten verteilen')
  if (nachWechsel) {
    await warteAuf(() => spiel().phase === 'verteilen', 'Direkt nach Spielerwechsel verteilt')
    const danach = spiel()
    assert.equal(danach.spielstatus.ziehungen, undefined)
    assert.equal(danach.kartengeber_id, vor.kartengeber_id)
    geld(416, 80, 4, 500)
    const wiederholung = await rpc(pageFuer(vor.kartengeber_id), 'verteilen', vor)
    assert.equal(wiederholung.erfolg, false)
    assert.deepEqual(spiel(), danach)
  }
  await alleSehen((page) => page.getByRole('heading', { name: 'Deine vier Packs' }))
  await Promise.all(spieler.map(async ({ id, page }) => {
    assert.equal(await page.locator('.kartengeber-anzeige').count(), 0)
    assert.equal(await page.getByText('Spielgebühr: 5 %', { exact: true }).count(), 0)
    const karten = JSON.parse(sql(
      `select karten from charwali_spieler_karten where tisch_id='${tableId}' and spieler_id='${id}'`,
    ))
    assert.equal(karten.length, 13)
    const packs = teilePacks(karten, id === vierlingSpieler)
    for (const [index, pack] of packs.entries()) {
      await page.getByLabel('Karten beim Antippen ablegen in').selectOption(String(index))
      for (const karte of pack) {
        const card = page.locator('.eigene-hand').getByRole('button', {
          name: `${karte.name} ${karte.farbe}`, exact: true,
        })
        await card.click({ timeout: 10000 })
      }
    }
    await klick(page, id === vierlingSpieler ? '9 Restkarten ablegen' : 'Letzte Karte ablegen')
    await klick(page, 'Runden starten')
  }))
  await warteAuf(() => spiel().phase === 'runde', 'Alle vier Packs bestätigt')
}

async function deckeAuf() {
  for (let pos = 0; pos < 4; pos++) {
    const vor = spiel()
    const { runde, aufdeckPosition, aufdeckReihenfolge } = vor.spielstatus
    assert.equal(aufdeckPosition, pos)
    const page = pageFuer(aufdeckReihenfolge[pos])
    await klick(page, pos === 0 ? 'Erste Karte aufdecken' : 'Nächste Karte aufdecken')
    await warteAuf(() => spiel().spielstatus.revision > vor.spielstatus.revision, `Aufdeckung ${runde}/${pos}`)
  }
}

async function rpc(page, aktion, vor, p_argumente = {}) {
  const token = await page.evaluate(() => JSON.parse(sessionStorage.getItem(
    Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token')),
  )).access_token)
  const response = await fetch(new URL('/rest/v1/rpc/charwali_spiel_aktion', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ p_tisch_id: tableId, p_revision: vor.spielstatus.revision, p_aktion: aktion, p_argumente }),
  })
  return response.json()
}

async function platzBesetzen(index) {
  const name = 'Testspieler ' + (index + 1)
  const email = `testspieler${index + 1}@example.com`
  const password = 'Nur-lokal-Charwali-Test-2026'
  const response = await fetch(new URL('/auth/v1/admin/users', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${adminKey}`, apikey: adminKey, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password, email_confirm: true }),
  })
  const user = await response.json()
  assert.ok(response.ok, JSON.stringify(user))
  const { id } = user
  assert.match(id, /^[0-9a-f-]{36}$/)
  sql(`insert into charwali_profile values ('${id}',${quotes(name)})`)
  const markiert = sql(`update spielstaende set spielstand=jsonb_set(spielstand,'{testfeld}','"bleibt"')
    where id='${id}' returning spielstand->>'testfeld'`)
  assert.match(markiert, /^bleibt(?:\nUPDATE 1)?$/, 'Testguthaben muss vor dem Spiel markiert sein.')
  const context = await browser.newContext()
  const page = await context.newPage()
  page.setDefaultTimeout(20000)
  const realtime = { anzahl: 0 }
  page.on('websocket', (socket) => {
    if (!socket.url().includes('/realtime/v1/')) return
    socket.on('framereceived', ({ payload }) => {
      if (String(payload).includes('"event":"postgres_changes"') ||
          String(payload).includes('"postgres_changes",')) realtime.anzahl++
    })
  })
  spieler.push({ id, page, name, realtime })
  await page.goto(app.href)
  await page.getByPlaceholder('Spielername').fill(name)
  await page.getByPlaceholder('E-Mail').fill(email)
  await page.getByPlaceholder('Passwort').fill(password)
  await klick(page, 'Anmelden')
  try {
    await page.getByRole('button', { name: /Tisch 1-A/ }).waitFor()
  } catch (error) {
    console.error(await page.locator('main').innerText())
    throw error
  }
  for (const tisch of [1, 2]) {
    assert.ok(await page.getByRole('button', { name: new RegExp(`Tisch ${tisch}-A`) }).isDisabled())
  }
  await klick(page, 'Tisch 3-A')
  assert.equal(await page.getByText(/Spielgebühr/).count(), 0)
  await klick(page, 'Spiel betreten')
  await klick(page, 'Bereit')
}

testlauf: try {
  for (let index = 0; index < 4; index++) await platzBesetzen(index)
  const ids = await Promise.all(spieler.map(({ page }) => page.evaluate(() => {
    const key = Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token'))
    return JSON.parse(sessionStorage.getItem(key)).user.id
  })))
  assert.deepEqual(ids, spieler.map(({ id }) => id))
  geld(400, 0, 0)
  for (const { page } of spieler.slice(1)) assert.equal(await button(page, '4 Karten ziehen').isDisabled(), true)
  await klick(spieler[0].page, '4 Karten ziehen')
  await warteAuf(() => sql("select coalesce(max(phase),'') from charwali_spiele") !== '', 'erste Ziehung')
  while (spiel().phase === 'bereit') {
    const revision = spiel().spielstatus.revision
    await klick(spieler[0].page, '4 Karten ziehen')
    await warteAuf(() => spiel().spielstatus.revision > revision, 'Stechen')
  }
  geld(320, 80, 0)
  await alleSehen((page) => page.getByText('Spielgebühr: 5 %', { exact: true }))
  await verteile()
  for (let runde = 1; runde <= 4; runde++) {
    await deckeAuf()
    const { gewinnerId, brutto, gebuehr, netto } = spiel().spielstatus.auszahlungen.at(-1)
    assert.deepEqual([brutto, gebuehr, netto], [20, 1, 19])
    geld(320 + 19 * runde, 80 - 20 * runde, runde)
    const name = spieler.find(({ id }) => id === gewinnerId).name
    const zeile = `${runde}. Runde – ${name} gewinnt 19 Token`
    await Promise.all(spieler.map(async ({ page }) => {
      await page.getByText(zeile, { exact: true }).waitFor()
      assert.equal(await page.locator('.statusbereich').getByText(/gewinnt .* Token/).count(), 1)
      assert.equal(await page.getByText(/Spielgebühr|Gewinnabrechnung/).count(), 0)
      assert.equal(await page.locator('.spieler-titel-aktiv').getByText(name, { exact: false }).count(), 1)
      if (runde < 4) {
        assert.equal(await page.locator('.gewinner-pack').count(), 1)
        await page.getByText(zeile, { exact: true }).waitFor({ state: 'hidden' })
        assert.equal(await page.locator('.spieler .vorderseite, .gewinner-pack, .spieler-titel-aktiv').count(), 0)
      } else {
        const packs = page.locator('.spieler .karten')
        assert.equal(await packs.count(), 4)
        assert.equal(await page.locator('.gewinner-pack').count(), 1)
        await packs.first().waitFor({ state: 'hidden' })
        assert.equal(await packs.count(), 0)
      }
    }))
  }
  const geber = spiel().spielstatus.rundeErgebnisse.at(-1).gewinnerId
  await alleSehen((page) => page.locator('.kartengeber-anzeige').filter({ hasText: 'Nächster Kartengeber' }))

  const aussteiger = spieler.find(({ id }) => id !== geber)
  const tokenVorher = sql(`select spielstand->>'token' from spielstaende where id='${aussteiger.id}'`)
  sql(`update spielstaende set spielstand=jsonb_set(spielstand,'{token}','19') where id='${aussteiger.id}'`)
  await aussteiger.page.getByText(/Dein Guthaben reicht für den Einsatz von 20 Token nicht aus/).waitFor()
  assert.ok(await button(aussteiger.page, 'Weiter spielen').isDisabled())
  const vor = spiel()
  const abgelehnt = await rpc(aussteiger.page, 'weiterspielen', vor, { handId: vor.spielstatus.handId })
  assert.match(abgelehnt.message, /nicht genug Token/)
  assert.deepEqual(spiel(), vor)
  sql(`update spielstaende set spielstand=jsonb_set(spielstand,'{token}','${tokenVorher}') where id='${aussteiger.id}'`)
  geld(396, 0, 4)

  await klick(aussteiger.page, 'Neues Spiel – Lobby')
  await warteAuf(() => spiel().phase === 'bereit', 'Freier Sitz nach Spielerwechsel')
  assert.equal(spiel().kartengeber_id, geber)
  if (process.argv.includes('--normale-hand')) {
    await klick(aussteiger.page, 'Tisch 3-A')
    await klick(aussteiger.page, 'Spiel betreten')
    await warteAuf(() => sql(`select count(*) from charwali_sitzplaetze
      where tisch_id='${tableId}' and spieler_id='${aussteiger.id}'`) === '1', 'Erneuter Beitritt desselben Spielers')
    geld(396, 0, 4)
    console.log('Vier Chromium-Sitzungen: normale Hand, vier Runden, Gebühren, Lobby und erneuter Beitritt geprüft.')
    break testlauf
  }
  await aussteiger.page.context().close()
  spieler.splice(spieler.indexOf(aussteiger), 1)
  await Promise.all(spieler.map(({ page }) => klick(page, 'Bereit')))
  await platzBesetzen(4)
  geld(496, 0, 4, 500)
  assert.equal(await button(pageFuer(geber), 'Spiel starten').count(), 0)
  assert.equal(await button(pageFuer(geber), '4 Karten ziehen').count(), 0)

  // Nur im lokalen Test eine deterministische zweite Kartenverteilung:
  // Alle 52 Karten genau einmal, der erste Sitz erhält sicher einen Vierling.
  sql(`create function public.charwali_test_vierling() returns trigger language plpgsql as $$
    begin
      select jsonb_agg(karte order by n) into new.karten from (
        select k as karte,row_number() over(order by (k->>'rang')::int,k->>'farbe') as n from charwali_deck() k
      ) d where ((n-1)/13)+1=(select platz_nummer from charwali_sitzplaetze
        where tisch_id=new.tisch_id and spieler_id=new.spieler_id);
      return new;
    end
    $$;
    create trigger charwali_test_vierling before insert on public.charwali_spieler_karten
      for each row execute function public.charwali_test_vierling()`)
  const vierlingSpieler = sql(`select spieler_id from charwali_sitzplaetze
    where tisch_id='${tableId}' and platz_nummer=1`)
  await verteile(vierlingSpieler, true)
  const kartenMenge = sql(`select count(distinct k->>'id')
    from charwali_spieler_karten h, jsonb_array_elements(h.karten) k where h.tisch_id='${tableId}'`)
  assert.equal(kartenMenge, '52')
  await deckeAuf()
  const vierling = spiel()
  assert.equal(vierling.phase, 'vierling')
  assert.equal(vierling.kartengeber_id, vierlingSpieler)
  const { brutto, gebuehr, netto } = vierling.spielstatus.auszahlungen[0]
  assert.deepEqual([brutto, gebuehr, netto], [80, 4, 76])
  geld(492, 0, 8, 500)
  await alleSehen((page) => page.getByText(/1\. Runde – .* gewinnt 76 Token/))
  await alleSehen((page) => page.locator('.gewinner-pack.vierling-leuchtet'))
  await Promise.all(spieler.map(async ({ id, page }) => {
    const token = sql(`select spielstand->>'token' from spielstaende where id='${id}'`)
    await page.locator('.spieler.unten .tokenstand').getByText(`Token: ${token}`, { exact: true })
      .waitFor({ state: 'visible', timeout: 15000 })
  }))
  if (process.env.CHARWALI_TEST_REALTIME === '1') {
    assert.ok(spieler.every(({ realtime }) => realtime.anzahl > 0),
      'Alle vier Sitzungen müssen echte Realtime-Änderungen empfangen.')
  }
  assert.equal(sql('select count(*) from charwali_gebuehrenbuchungen'), '5')
  assert.equal(sql("select count(*) from spielstaende where spielstand->>'testfeld'='bleibt'"), '5')

  await Promise.all(spieler.filter(({ id }) => id !== vierlingSpieler).map(({ page }) => klick(page, 'Weiter spielen')))
  await klick(pageFuer(vierlingSpieler), 'Weiter spielen')
  await warteAuf(() => spiel().phase === 'neuerGeber', 'Hand nach Einzelzustimmungen gestartet')
  assert.equal(spiel().kartengeber_id, vierlingSpieler)
  geld(412, 80, 8, 500)
  console.log('Vier unabhängige Chromium-Kontexte: Rundenauswertung, Spielerwechsel, Guthabensperre, Vierling und Fortsetzung geprüft.')
} finally {
  await browser.close()
}
