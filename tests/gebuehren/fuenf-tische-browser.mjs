import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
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
const quotes = (text) => "'" + String(text).replaceAll("'", "''") + "'"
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
  args: [
    '--no-sandbox', '--disable-dev-shm-usage', '--disable-background-timer-throttling',
    '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows',
  ],
})
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click({ timeout: 20000 })
function teilePacks(karten) {
  const packs = Array.from({ length: 4 }, (_, n) => karten.slice(n * 3, n * 3 + 3))
  packs.sort((a, b) => vergleichePacks(b, a))
  return packs
}


// Ausschließlich für die isolierte, freigegebene Testdatenbank mit der im
// Bericht beschriebenen Kartenverteilung ohne Vierling.
assert.equal(sql('select count(*) from spielstaende'), '0')
const tische = [[1, 5, 1], [2, 10, 2], [3, 20, 4], [4, 50, 10], [5, 100, 20]]

async function spielerAnmelden(tisch, sitz) {
  const name = `Test ${tisch}-${sitz}`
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
  sql(`insert into charwali_profile values ('${id}',${quotes(name)});
       insert into spielstaende values ('${id}','{"token":200}',now())`)
  const context = await browser.newContext()
  const page = await context.newPage()
  page.setDefaultTimeout(20000)
  await page.addInitScript(() => {
    window.charwaliTestergebnisse = []
    new MutationObserver(() => {
      const zeilen = [...document.querySelectorAll('.statusbereich p > strong')]
        .map((element) => element.textContent.trim())
        .filter((text) => /^\d+\. Runde – .* gewinnt \d+ Token$/.test(text))
      if (zeilen.length) window.charwaliTestergebnisse.push(zeilen)
    }).observe(document, { subtree: true, childList: true, characterData: true })
  })
  await page.goto(app.href)
  await page.getByPlaceholder('Spielername').fill(name)
  await page.getByPlaceholder('E-Mail').fill(email)
  await page.getByPlaceholder('Passwort').fill(password)
  await klick(page, 'Anmelden')
  await page.waitForFunction((id) => {
    const key = Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token'))
    return JSON.parse(sessionStorage.getItem(key))?.user.id === id
  }, id)
  return { id, name, page, context }
}

function parallelStart(anzahl) {
  const aktiveTische = []
  let freigeben, ablehnen
  const alleAktiv = new Promise((resolve, reject) => {
    freigeben = resolve
    ablehnen = reject
  })
  void alleAktiv.catch(() => {})
  return {
    async warten(tischId, personen, topf) {
      aktiveTische.push({ tischId, personen, topf })
      if (aktiveTische.length === anzahl) {
        try {
          assert.equal(new Set(aktiveTische.flatMap((t) => t.personen)).size, anzahl * 4)
          for (const t of aktiveTische) {
            assert.equal(sql(`select spielstatus->>'topf' from charwali_spiele
              where tisch_id='${t.tischId}' and phase in ('neuerGeber','gezogen')`), String(t.topf))
          }
          freigeben()
        } catch (error) {
          ablehnen(error)
        }
      }
      await alleAktiv
    },
    ablehnen,
  }
}

async function spieleTisch([nummer, einsatz, gebuehrGesamt], start) {
  const tableId = sql(`select id from charwali_tische where tisch_nummer=${nummer} and einsatz=${einsatz} and not wartung`)
  assert.match(tableId, /^[0-9a-f-]{36}$/)
  const spiel = () => {
    const zeile = sql(`select row_to_json(s) from charwali_spiele s where tisch_id='${tableId}'`)
    return zeile ? JSON.parse(zeile) : null
  }
  const personen = []
  const pageFuer = (id) => {
    const person = personen.find((eintrag) => eintrag.id === id)
    assert.ok(person, `Tisch ${nummer}: unerwarteter Spieler`)
    return person.page
  }
  const alle = (pruefung) => Promise.all(personen.map(pruefung))
  const topfStart = einsatz * 4
  const saldoPruefen = (topfSoll, gebuehrSoll) => {
    const [guthaben, topf, gebuehr] = sql(`select
      (select sum((spielstand->>'token')::integer) from spielstaende
        where id in (${personen.map(({ id }) => quotes(id)).join(',')})),
      (select coalesce((spielstatus->>'topf')::integer,0) from charwali_spiele where tisch_id='${tableId}'),
      (select coalesce(sum(gebuehr),0) from charwali_gebuehrenbuchungen where tisch_id='${tableId}')`)
      .split('|').map(Number)
    assert.deepEqual([guthaben, topf, gebuehr], [800 - topfSoll - gebuehrSoll, topfSoll, gebuehrSoll])
  }
  console.log(`Tisch ${nummer}: Anmeldung`)
  for (let sitz = 1; sitz <= 4; sitz++) {
    const person = await spielerAnmelden(nummer, sitz)
    personen.push(person)
    await klick(person.page, `Tisch ${nummer}-A`)
    await klick(person.page, 'Spiel betreten')
    await klick(person.page, 'Bereit')
  }
  assert.deepEqual(sql(`select spieler_id from charwali_sitzplaetze
    where tisch_id='${tableId}' order by platz_nummer`).split('\n'), personen.map(({ id }) => id))
  for (const { page } of personen.slice(1)) assert.ok(await button(page, '4 Karten ziehen').isDisabled())
  do {
    const revision = spiel()?.spielstatus.revision ?? 0
    await klick(personen[0].page, '4 Karten ziehen')
    await warteAuf(() => spiel()?.spielstatus.revision > revision, `Ziehung an Tisch ${nummer}`)
  } while (spiel().phase === 'bereit')
  saldoPruefen(topfStart, 0)
  await start.warten(tableId, personen.map(({ id }) => id), topfStart)
  console.log(`Tisch ${nummer}: Einsatz gebucht, Kartenverteilung`)
  await alle(({ page }) => page.getByText('Spielgebühr: 5 %', { exact: true }).waitFor())
  await klick(pageFuer(spiel().kartengeber_id), 'Karten verteilen')
  await alle(async ({ id, page }) => {
    await page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
    const karten = JSON.parse(sql(`select karten from charwali_spieler_karten
      where tisch_id='${tableId}' and spieler_id='${id}'`))
    assert.equal(karten.length, 13)
    for (const [index, pack] of teilePacks(karten).entries()) {
      await page.getByLabel('Karten beim Antippen ablegen in').selectOption(String(index))
      for (const karte of pack) {
        await page.locator('.eigene-hand').getByRole('button',
          { name: `${karte.name} ${karte.farbe}`, exact: true })
          .click({ timeout: 15000 })
      }
    }
    await klick(page, 'Letzte Karte ablegen')
    await klick(page, 'Runden starten')
  })
  await warteAuf(() => spiel().phase === 'runde', `Sortierung an Tisch ${nummer}`)
  console.log(`Tisch ${nummer}: Sortierung bestätigt`)
  assert.equal(sql(`select count(distinct k->>'id')
    from charwali_spieler_karten h, jsonb_array_elements(h.karten) k where h.tisch_id='${tableId}'`), '52')

  for (let runde = 1; runde <= 4; runde++) {
    for (let pos = 0; pos < 4; pos++) {
      const { revision, aufdeckPosition, aufdeckReihenfolge } = spiel().spielstatus
      assert.equal(aufdeckPosition, pos)
      await klick(pageFuer(aufdeckReihenfolge[pos]), pos === 0 ? 'Erste Karte aufdecken' : 'Nächste Karte aufdecken')
      await warteAuf(() => spiel().spielstatus.revision > revision, `Aufdecken an Tisch ${nummer}`)
    }
    const { gewinnerId, brutto, gebuehr, netto } = spiel().spielstatus.auszahlungen.at(-1)
    const kumuliert = Math.floor(runde * einsatz * 5 / 100)
    const gebuehrSoll = kumuliert - Math.floor((runde - 1) * einsatz * 5 / 100)
    assert.deepEqual([brutto, gebuehr, netto], [einsatz, gebuehrSoll, einsatz - gebuehrSoll])
    saldoPruefen(topfStart - runde * einsatz, kumuliert)
    const name = personen.find(({ id }) => id === gewinnerId).name
    await alle(async ({ page }) => {
      const ergebnis = `${runde}. Runde – ${name} gewinnt ${netto} Token`
      await page.waitForFunction((text) => window.charwaliTestergebnisse.some(
        (zeilen) => zeilen.length === 1 && zeilen[0] === text,
      ), ergebnis)
      if (runde < 4) await page.getByText(ergebnis, { exact: true }).waitFor({ state: 'hidden' })
    })
  }
  await alle(async ({ id, page }) => {
    const token = sql(`select spielstand->>'token' from spielstaende where id='${id}'`)
    await page.locator('.spieler.unten .tokenstand').getByText(`Token: ${token}`, { exact: true }).waitFor()
    await page.locator('.kartengeber-anzeige').filter({ hasText: 'Nächster Kartengeber' }).waitFor()
  })
  assert.equal(sql(`select count(*),sum(brutto),sum(gebuehr),sum(netto)
    from charwali_gebuehrenbuchungen where tisch_id='${tableId}'`),
  [4, topfStart, gebuehrGesamt, topfStart - gebuehrGesamt].join('|'))
  await alle(({ context }) => context.close())
  console.log(`Tisch ${nummer}: vier Runden, Topf ${topfStart}, Gebühr ${gebuehrGesamt}, Netto ${topfStart - gebuehrGesamt}`)
}

try {
  for (const gruppe of [tische.slice(0, 2), tische.slice(2, 4), tische.slice(4)]) {
    const start = parallelStart(gruppe.length)
    await Promise.all(gruppe.map((tisch) => spieleTisch(tisch, start).catch((error) => {
      start.ablehnen(error)
      throw error
    })))
    if (gruppe.length > 1) console.log(`Parallelbetrieb bestätigt: Tische ${gruppe.map(([nummer]) => nummer).join(' und ')}`)
  }
} finally {
  await browser.close()
}
