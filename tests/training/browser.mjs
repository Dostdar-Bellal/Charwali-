import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { createRequire } from 'node:module'

const { chromium, devices, webkit } = createRequire(import.meta.url)('playwright-core')
const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
assert.equal(api.hostname, '127.0.0.1')
assert.equal(app.hostname, '127.0.0.1')
const adminKey = process.env.CHARWALI_TEST_SERVICE_KEY
const db = process.env.CHARWALI_TEST_DB_CONTAINER
assert.ok(adminKey)
assert.match(db ?? '', /^charwali-(training|.*test.*)-db$/)
const sql = (query) => execFileSync('docker', [
  'exec', db, 'psql', '-X', '-q', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query,
], { encoding: 'utf8' }).trim()
const literal = (text) => "'" + String(text).replaceAll("'", "''") + "'"
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click({ timeout: 20000 })
async function warteAuf(pruefung, beschreibung, zeitlimit = 25000) {
  const ende = Date.now() + zeitlimit
  while (Date.now() < ende) {
    const wert = await pruefung()
    if (wert) return wert
    await new Promise((resolve) => setTimeout(resolve, 200))
  }
  throw new Error('Zeitlimit: ' + beschreibung)
}
const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage', '--disable-background-timer-throttling'],
})
const safari = process.env.CHARWALI_TEST_WEBKIT ? await webkit.launch() : null
const suffix = randomUUID().slice(0, 6)
const geraete = [{ viewport: { width: 1440, height: 900 } }, devices['Pixel 7'], devices['iPhone 13']]
const option = ['1 echter Spieler und 3 Computerspieler', '2 echte Spieler und 2 Computerspieler',
  '3 echte Spieler und 1 Computerspieler']

async function anmelden(name, land, geraet) {
  const email = `${randomUUID()}@example.com`
  const password = randomUUID()
  const response = await fetch(new URL('/auth/v1/admin/users', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${adminKey}`, apikey: adminKey, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password, role: 'authenticated', email_confirm: true }),
  })
  assert.ok(response.ok)
  const { id } = await response.json()
  assert.match(id, /^[0-9a-f-]{36}$/)
  sql(`insert into charwali_profile(id,spieler_name,land_code) values ('${id}',${literal(name)},'${land}');
       insert into spielstaende values ('${id}', '{"token":0,"bestehend":true}', now())`)
  const engine = geraet === geraete[2] && safari ? safari : browser
  const context = await engine.newContext(geraet)
  const page = await context.newPage()
  await page.goto(app.href)
  await page.getByPlaceholder('Spielername').fill(name)
  await page.getByPlaceholder('E-Mail').fill(email)
  await page.getByPlaceholder('Passwort').fill(password)
  await klick(page, 'Anmelden')
  await button(page, 'Computerspiel – Training').waitFor()
  return { id, page, context, name }
}

async function flagge(page, bereich, land) {
  const element = page.locator(`${bereich} .spielerland`).filter({ hasText: land })
  await element.waitFor()
  await element.locator('img').evaluate((bild) => bild.decode())
  assert.ok(await element.locator('img').evaluate((bild) =>
    bild.naturalWidth > 0 && (bild.src.includes('.svg') || bild.src.startsWith('data:image/svg+xml'))))
}

const spiel = (raum) => JSON.parse(sql(`select row_to_json(r) from charwali_trainingsraeume r where id='${raum}'`))
const packsFuer = (raum, id) => JSON.parse(sql(`select charwali_training_autopacks(karten, '[[],[],[],[]]')
  from charwali_trainingssitze where raum_id='${raum}' and sitz_id='${id}'`))
const kartenwahl = (page, karte) => page.locator('.eigene-hand').getByRole('button', {
  name: `${karte.name} ${karte.farbe}`, exact: true,
})
const einzelnerSitz = (raum, id) => JSON.parse(sql(`select row_to_json(s) from charwali_trainingssitze s
  where raum_id='${raum}' and sitz_id='${id}'`))

async function rpc(page, funktion, parameter) {
  const session = await page.evaluate(() => JSON.parse(sessionStorage.getItem(
    Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token')))))
  const response = await fetch(new URL(`/rest/v1/rpc/${funktion}`, api), {
    method: 'POST',
    headers: { authorization: `Bearer ${session.access_token}`, 'content-type': 'application/json' },
    body: JSON.stringify(parameter),
  })
  return { ok: response.ok, data: await response.json() }
}

async function ausspielen(raum, personen, parallelesAufdecken) {
  await warteAuf(() => spiel(raum).phase === 'runde', 'Rundenbeginn', 105000)
  const bis = Date.now() + 75000
  while (Date.now() < bis) {
    const stand = spiel(raum)
    if (['auswertung', 'vierling'].includes(stand.phase)) return stand
    const { aufdeckPosition, aufdeckReihenfolge, revision } = stand.spielstatus
    const person = personen.find(({ id }) => id === aufdeckReihenfolge[aufdeckPosition])
    if (person) {
      const name = aufdeckPosition === 0 ? 'Erste Karte aufdecken' : 'Nächste Karte aufdecken'
      if (parallelesAufdecken && aufdeckPosition === 3 && stand.spielstatus.runde === 0) {
        const anfragen = await Promise.all([1, 2].map(() => rpc(person.page, 'charwali_training', {
          p_aktion: 'aufdecken', p_raum: raum, p_argumente: { revision },
        })))
        assert.equal(anfragen.filter(({ ok }) => ok).length, 1)
        assert.equal(sql(`select count(*) from charwali_trainingsgewinne
          where hand_id='${stand.spielstatus.handId}' and runde=1`), '1')
      } else {
        await klick(person.page, name)
      }
    }
    await warteAuf(() => spiel(raum).spielstatus.revision !== revision, 'Aufdecken')
  }
  throw new Error('Keine Auswertung')
}

async function modus(anzahl) {
  const personen = await Promise.all(Array.from({ length: anzahl }, (_, n) =>
    anmelden([`بازیکن ${anzahl}-${suffix}`, `لاعب ${anzahl}-${suffix}`, `Ірина ${anzahl}-${suffix}`][n], ['IR', 'IQ', 'UA'][n], geraete[n])))
  const [gastgeber] = personen
  const page = gastgeber.page
  await flagge(page, '.spielehalle', 'Iran')
  assert.equal(await page.locator('.spielehalle bdi').filter({ hasText: gastgeber.name })
    .evaluate((el) => getComputedStyle(el).direction), 'rtl')
  if (anzahl === 2) {
    await klick(page, 'Profil bearbeiten')
    await page.getByLabel('Land und Flagge').selectOption('AF')
    await klick(page, 'Speichern')
    await flagge(page, '.spielehalle', 'Afghanistan')
    // Fünf historische, isolierte Belege. Das Testkonto kann bei 0 Token
    // bleiben, wenn es die bereits erhaltenen Token vorher ausgegeben hat.
    sql(`insert into charwali_trainingsgewinne
      select gen_random_uuid(),1,'${gastgeber.id}',2,clock_timestamp() from generate_series(1,5)`)
  }
  await klick(page, 'Computerspiel – Training')
  await klick(page, option[anzahl - 1])
  if (anzahl > 1) {
    const code = page.getByLabel('Einladungscode', { exact: true })
    await code.waitFor()
    const raum = await code.inputValue()
    for (const { page: mitspieler } of personen.slice(1)) {
      await klick(mitspieler, 'Computerspiel – Training')
      await mitspieler.getByLabel('Einladungscode', { exact: true }).fill(raum)
      await klick(mitspieler, 'Training beitreten')
    }
  }
  const raum = await warteAuf(() => sql(`select raum_id from charwali_trainingssitze where konto_id='${gastgeber.id}'`),
    'Raum-ID')
  const ausgangshand = await warteAuf(() => spiel(raum).spielstatus.handId, 'Hand-ID')
  await Promise.all(personen.map(async ({ page }) => {
    await flagge(page, '.tisch', anzahl === 2 ? 'Afghanistan' : 'Iran')
    await warteAuf(async () => await page.getByText('Computerspieler', { exact: true }).count() === 4 - anzahl,
      'Kennzeichnung der Computerspieler')
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1))
    if (personen[1]) {
      const arabischerName = page.locator('.spieler h3 bdi').filter({ hasText: personen[1].name })
      assert.equal(await arabischerName.evaluate((el) => getComputedStyle(el).direction), 'rtl')
    }
  }))
  const geber = personen.find(({ id }) => id === spiel(raum).kartengeber_id)
  if (geber) await klick(geber.page, 'Karten verteilen')
  await warteAuf(() => spiel(raum).phase === 'verteilen', 'Karten ausgeteilt')
  assert.equal(sql(`select extract(epoch from (sortier_ende-sortier_start))::int
    from charwali_trainingsraeume where id='${raum}'`), '90')

  if (anzahl === 2) {
    // Jeder Sitz bekommt eine andere Farbe und dieselben Ränge. Der
    // Kartengeber deckt bei Gleichstand zuletzt auf und gewinnt das Pack.
    sql(`with deck as (
        select k from charwali_trainingssitze s, jsonb_array_elements(s.karten) k where s.raum_id='${raum}'
      ), haende as (
        select row_number() over (order by k->>'farbe') platz,jsonb_agg(k) karten from deck group by k->>'farbe'
      )
      update charwali_trainingssitze s set karten=h.karten,
        packs=case when konto_id is null then charwali_training_autopacks(h.karten,'[[],[],[],[]]') end
      from haende h where s.raum_id='${raum}' and s.platz=h.platz;
      update charwali_trainingsraeume set kartengeber_id='${gastgeber.id}' where id='${raum}'`)
    await page.getByText('10 von 10 Token in den letzten 24 Stunden gewonnen.', { exact: false }).waitFor()
  }
  if (anzahl === 3) {
    // Reproduzierbarer Vierling, aufgebaut aus den 52 Karten genau dieser Hand.
    sql(`with deck as (
        select k from charwali_trainingssitze s, jsonb_array_elements(s.karten) k where s.raum_id='${raum}'
      ), geordnet as (
        select k,row_number() over (order by (k->>'rang')::int desc, k->>'id') n from deck
      ), haende as (
        select (n-1)/13+1 platz,jsonb_agg(k order by n) karten from geordnet group by 1
      )
      update charwali_trainingssitze s set karten=h.karten,
        packs=case when konto_id is null then charwali_training_autopacks(h.karten,'[[],[],[],[]]') end
      from haende h where s.raum_id='${raum}' and s.platz=h.platz`)
  }

  const sorter = personen.map(async ({ id, page }, index) => {
    await page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
    const packs = packsFuer(raum, id)
    if (anzahl === 1) {
      const gruppe = packs.find((p) => p.length === 3)
      for (const karte of gruppe) await kartenwahl(page, karte).click()
      await warteAuf(() => einzelnerSitz(raum,id).entwurf[0].length === 3, 'Entwurf auf dem Server')
      const sortierEnde = Date.parse(spiel(raum).sortier_ende)
      await page.reload()
      await page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
      assert.equal(spiel(raum).spielstatus.handId, ausgangshand)
      assert.equal(Date.parse(spiel(raum).sortier_ende), sortierEnde)
      assert.equal(await page.locator('.pack-feld').first().locator('.spielkarte').count(), 3)
      await warteAuf(() => einzelnerSitz(raum,id).packs, 'Automatische Sortierung nach 90 Sekunden', 100000)
      assert.ok(Date.now() >= sortierEnde - 100)
      assert.ok(einzelnerSitz(raum,id).packs.some((pack) =>
        pack.map(({ id }) => id).sort().join() === gruppe.map(({ id }) => id).sort().join()))
      return
    }
    for (const [pos, pack] of packs.entries()) {
      for (const karte of pack) {
        const locator = kartenwahl(page, karte)
        if (index === 0) await locator.dragTo(page.locator('.pack-feld').nth(pos))
        else await locator.tap()
      }
    }
    if (packs[0].length !== 4) await klick(page, 'Letzte Karte ablegen')
    if (packs[0].length === 4) await klick(page, '9 Restkarten ablegen')
    await klick(page, 'Runden starten')
  })
  await Promise.all(sorter)
  const ende = await ausspielen(raum, personen, anzahl === 2)
  if (anzahl === 2) {
    assert.equal(ende.spielstatus.auszahlungen[0].gewinnerId, gastgeber.id)
    assert.equal(ende.spielstatus.auszahlungen[0].netto, 0)
  }
  if (anzahl === 3) {
    assert.equal(ende.phase, 'vierling')
    assert.equal(ende.spielstatus.auszahlungen[0].gewinnerId, gastgeber.id)
    assert.equal(ende.spielstatus.auszahlungen[0].netto, 4)
  }
  assert.equal(sql(`select count(*) from charwali_gebuehrenbuchungen where hand_id='${ausgangshand}'`), '0')
  await button(page, 'Weiter spielen').waitFor()
  await page.reload()
  await button(page, 'Weiter spielen').waitFor()
  assert.equal(spiel(raum).spielstatus.handId, ausgangshand)
  const guthaben = (id) => Number(sql(`select spielstand->>'token' from spielstaende where id='${id}'`))
  for (const { id } of personen) {
    assert.equal(guthaben(id), ende.spielstatus.auszahlungen
      .filter(({ gewinnerId }) => gewinnerId === id).reduce((sum, { netto }) => sum + netto, 0))
  }
  if (anzahl >= 2) {
    for (const person of personen) await klick(person.page, 'Weiter spielen')
    await warteAuf(() => spiel(raum).spielstatus.handId !== ausgangshand, 'Fortsetzung')
    assert.equal(spiel(raum).kartengeber_id, ende.kartengeber_id)
  } else {
    await klick(page, 'Neues Spiel – Lobby')
    await button(page, 'Computerspiel – Training').waitFor()
  }
  await Promise.all(personen.map(({ context }) => context.close()))
  console.log(`Training ${anzahl}+${4 - anzahl}: ${ende.phase}, Länder, Guthaben und Wiederverbindung geprüft`)
}

async function flaggenAmNormalenTisch() {
  const { page, context, name } = await anmelden(`ایران ${suffix}`, 'IR', geraete[2])
  await flagge(page, '.spielehalle', 'Iran')
  const landGeaendert = await rpc(page, 'charwali_profil_speichern', { p_spieler_name: name, p_land_code: 'AF' })
  assert.ok(landGeaendert.ok)
  await flagge(page, '.spielehalle', 'Afghanistan')
  await klick(page, 'Tisch 5-A')
  await klick(page, 'Spiel betreten')
  await flagge(page, '.tisch .spieler.unten', 'Afghanistan')
  assert.equal(await page.locator('.spieler.unten h3 bdi').textContent(), name)
  assert.equal(await page.locator('.spieler.unten h3 bdi').evaluate((el) => getComputedStyle(el).direction), 'rtl')
  await context.close()
  console.log('Normaler Tisch: persischer Name, SVG und Profilaktualisierung ohne Reload auf iPhone-Bildschirmgröße')
}

try {
  // Gleichzeitig mit dem Echtzeit-Countdown laufen zwei weitere unabhängige Räume.
  await Promise.all([...[1, 2, 3].map(modus), flaggenAmNormalenTisch()])
} finally {
  await Promise.all([browser.close(), safari?.close()])
}
