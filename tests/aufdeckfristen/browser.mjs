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

async function spieler(nummer, geraet, name = `Fristentest ${nummer} ${suffix}`, registrieren = false) {
  const email = `${randomUUID()}@example.com`
  const password = randomUUID()
  let id
  const context = await (geraet && safari ? safari : browser).newContext(geraet)
  await context.addInitScript(() => {
    window.aufdeckfrequenzen = []
    window.aufdeckfarben = []
    new MutationObserver(() => {
      const aktuelleFarbe = document.querySelector('.aufdeckuhr')?.className
      if (aktuelleFarbe && !window.aufdeckfarben.includes(aktuelleFarbe)) window.aufdeckfarben.push(aktuelleFarbe)
    }).observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['class'] })
    const { start } = OscillatorNode.prototype
    OscillatorNode.prototype.start = function (...args) {
      window.aufdeckfrequenzen.push(this.frequency.value)
      return start.apply(this, args)
    }
  })
  const page = await context.newPage()
  if (registrieren) {
    await page.goto(app.href)
    await page.getByRole('button', { name: 'Konto erstellen', exact: true }).click()
    await page.getByPlaceholder('Spielername').fill(name)
    await page.getByPlaceholder('E-Mail').fill(email)
    await page.getByPlaceholder('Passwort').fill(password)
    await page.getByRole('checkbox', { name: /mindestens 18/ }).check()
    await page.getByRole('checkbox', { name: /Ich akzeptiere die Nutzungsbedingungen/ }).check()
    await klick(page, 'Registrieren')
    id = await warte(() => sql(`select id from auth.users where email='${email}'`), 'Konto registriert')
    assert.equal(sql(`select spielstand from spielstaende where id='${id}'`), '{"token": 100}')
    assert.equal(sql(`select count(*) from charwali_sitzplaetze where spieler_id='${id}'`), '0')
  } else {
    const response = await fetch(new URL('/auth/v1/admin/users', api), {
      method: 'POST',
      headers: { authorization: `Bearer ${admin}`, apikey: admin, 'content-type': 'application/json' },
      body: JSON.stringify({ email, password, role: 'authenticated', email_confirm: true }),
    })
    assert.ok(response.ok)
    const konto = await response.json()
    id = konto.id
    assert.match(id, /^[0-9a-f-]{36}$/)
    sql(`insert into charwali_profile(id,spieler_name) values ('${id}','${name}');
      insert into spielstaende values ('${id}','{"token":200}',now()) on conflict (id) do nothing`)
  }
  const anmelden = async (url = app.href, seite = page) => {
    await seite.goto(url)
    await seite.getByPlaceholder('Spielername').fill(name)
    await seite.getByPlaceholder('E-Mail').fill(email)
    await seite.getByPlaceholder('Passwort').fill(password)
    await klick(seite, 'Anmelden')
    await seite.waitForFunction(() => Object.keys(sessionStorage).some((key) =>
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
  return { id, page, context, anmelden, rpc }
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

const tischId = sql("select id from charwali_tische where tisch_nummer=1 and not wartung")
assert.match(tischId, /^[0-9a-f-]{36}$/)
assert.equal(sql(`select count(*) from charwali_sitzplaetze where tisch_id='${tischId}' and spieler_id is not null`), '0')
const stand = () => {
  const zeile = sql(`select row_to_json(s) from charwali_spiele s where tisch_id='${tischId}'`)
  return zeile ? JSON.parse(zeile) : null
}
const sitze = () => sql(`select coalesce(spieler_id::text,'frei') from charwali_sitzplaetze
  where tisch_id='${tischId}' order by platz_nummer`).split('\n')
const abbildung = (seite) => seite.locator('.aufdeckuhr')
function testhand(runde, verwarnungen = {}) {
  const handId = randomUUID()
  const reihe = sitze()
  assert.ok(reihe.every((id) => /^[0-9a-f-]{36}$/.test(id)))
  sql(`delete from charwali_spieler_karten where tisch_id='${tischId}';
    with deck as (
      select k,row_number() over(order by (k->>'rang')::int desc,k->>'id') n from public.charwali_deck() k
    ), gruppen as (
      select (n-1)/13+1 platz, ((n-1)%13)/3 pack, jsonb_agg(k order by n) karten from deck group by 1,2
    ), haende as (
      select platz,jsonb_agg(karten order by pack) filter(where pack<4) packs from gruppen group by platz
    )
    insert into charwali_spieler_karten(tisch_id,spieler_id,karten,packs,sortieren_fertig)
    select s.tisch_id,s.spieler_id,(select jsonb_agg(k order by n) from deck where (n-1)/13+1=s.platz_nummer),h.packs,true
    from charwali_sitzplaetze s join haende h on h.platz=s.platz_nummer where s.tisch_id='${tischId}';
    insert into charwali_spiele(tisch_id,phase,kartengeber_id,aktuelle_runde,spielstatus)
    values ('${tischId}','runde','${reihe[3]}',${runde},'${JSON.stringify({
      handId, revision: 1, runde, topf: 5 * (4 - runde), einsatzProSpieler: 5, aufdeckPosition: 0,
      aktuelleAufdeckungen: [], rundeErgebnisse: [], aufdeckReihenfolge: reihe, verwarnungen,
    })}')
    on conflict(tisch_id) do update set phase=excluded.phase,kartengeber_id=excluded.kartengeber_id,
      aktuelle_runde=excluded.aktuelle_runde,spielstatus=excluded.spielstatus`)
  return handId
}

// The separate trusted scheduler is independent of every browser context.
// The production migration registers the same function in pg_cron.
let workerfehler
const scheduler = setInterval(() => {
  try {
    const ausgabe = execFileSync('docker', [
      'exec', db, 'psql', '-X', '-q', '-U', 'postgres', '-d', process.env.CHARWALI_TEST_DB_NAME ?? 'postgres',
      '-v', 'ON_ERROR_STOP=1', '-At', '-c', 'select public.charwali_fristen_abarbeiten()',
    ], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
    assert.equal(ausgabe.trim(), '')
  } catch (error) {
    workerfehler = error
  }
}, 500)

try {
  const [host, gast1, gast2, gast3, ersatz] = await Promise.all([
    spieler(0, undefined, `بازیکن ${suffix}`), spieler(1), spieler(2), spieler(3, devices['iPhone 13']), spieler(4, undefined, undefined, true),
  ])
  await host.anmelden()
  await klick(host.page, 'Tisch 1-A')
  const willkommen = host.page.locator('.lobby-tisch').getByText('Willkommen,', { exact: false })
  await willkommen.getByText(`بازیکن ${suffix}`, { exact: true }).waitFor()
  await klick(host.page, 'Spiel betreten')

  const einladung = await einladen(host.page, 1)
  await Promise.all([gast1.anmelden(einladung.link), gast2.anmelden(), gast3.anmelden()])
  await klick(gast1.page, 'Spiel betreten')
  await normalBeitreten(gast2.page, 1, 5)
  await normalBeitreten(gast3.page, 1, 5)
  const einladungsAuswahl = host.page.getByLabel('Plätze für 5 Minuten reservieren')
  const einladungGesperrt = async () => (await einladungsAuswahl.isDisabled()) &&
    (await button(host.page, 'Einladung erstellen').isDisabled()) &&
    (await button(host.page, 'Code kopieren').isDisabled()) && (await button(host.page, 'Link kopieren').isDisabled())
  await warte(einladungGesperrt, 'alle Einladungsbedienelemente gesperrt')
  await klick(gast3.page, 'Tisch verlassen')
  await warte(async () => await einladungsAuswahl.isEnabled() && await button(host.page, 'Code kopieren').isEnabled(),
    'Einladungsbedienelemente ohne Reload freigegeben')
  await normalBeitreten(gast3.page, 1, 5)
  await warte(() => sitze().every((id) => id !== 'frei'), 'vier Sitze belegt')

  const handId = testhand(3, { [host.id]: 3 })
  const frist = stand().spielstatus.aufdeckenBis
  for (const { page } of [host, gast1, gast2, gast3]) {
    await abbildung(page).waitFor()
    assert.ok(await abbildung(page).locator('i').count() <= 15)
  }
  await gast3.page.locator('.aufdeckuhr.gruen').waitFor()
  assert.ok(await gast3.page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1))
  await host.context.setOffline(true)
  await new Promise((resolve) => setTimeout(resolve, 750))
  assert.equal(stand().spielstatus.aufdeckenBis, frist)
  await host.context.setOffline(false)
  await host.page.reload({ waitUntil: 'commit' })
  assert.equal(stand().spielstatus.handId, handId)
  assert.equal(stand().spielstatus.aufdeckenBis, frist)
  await gast1.page.waitForFunction(() => ['gruen', 'gelb', 'rot']
    .every((farbe) => window.aufdeckfarben.includes('aufdeckuhr ' + farbe)))
  await warte(() => stand().spielstatus.verwarnungen[host.id] === 4, 'echte 15-Sekunden-Frist')
  assert.ok(Date.now() >= Date.parse(frist))
  await gast1.page.waitForFunction(() => window.aufdeckfrequenzen.includes(840) &&
    window.aufdeckfrequenzen.includes(380))
  await host.page.getByRole('img', { name: '4 Verwarnungen' }).waitFor()
  await host.page.getByRole('timer', { name: /Rückmeldefrist/ }).waitFor()
  await ersatz.page.getByText('Ersatzspieler gesucht – 1 Platz', { exact: true }).waitFor()
  await klick(ersatz.page, 'Für freien Platz melden')
  const nachfolgendeSpieler = [gast1, gast2, gast3]
  for (const id of sitze().slice(1)) {
    await klick(nachfolgendeSpieler.find((person) => person.id === id).page, 'Nächste Karte aufdecken')
  }
  await warte(() => stand().phase === 'auswertung', 'Auswertung nach rechtzeitigen Zügen')
  await klick(host.page, 'Anwesenheit bestätigen')
  await warte(() => Object.keys(stand().spielstatus.rueckmeldungen).length === 0, 'rechtzeitige Rückmeldung')
  assert.equal(sitze()[0], host.id)
  assert.equal(sql(`select status from charwali_ersatzwarteliste where hand_id='${handId}' and spieler_id='${ersatz.id}'`), 'beendet')
  console.log('Vier Browser: Farben, Töne, vierte Verwarnung, Reload, Rückmeldung und Einladungssperre bestanden')

  const fotoEingabe = ersatz.page.locator('.lobby-profilfoto input')
  const png = await ersatz.page.evaluate(() => {
    const canvas = document.createElement('canvas')
    canvas.width = canvas.height = 32
    const zeichnung = canvas.getContext('2d')
    zeichnung.fillStyle = '#339966'
    zeichnung.fillRect(0, 0, 32, 32)
    return canvas.toDataURL('image/png').split(',')[1]
  })
  await ersatz.page.getByRole('button', { name: 'Profilbild ändern' }).click()
  await fotoEingabe.setInputFiles({ name: 'profil.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64') })
  await ersatz.page.getByRole('dialog').getByRole('button', { name: 'Speichern' }).click()
  await ersatz.page.getByText('Dein Profilfoto wurde gespeichert.', { exact: true }).waitFor()
  const foto = sql(`select profilfoto from charwali_profile where id='${ersatz.id}'`)
  assert.match(foto, /^data:image\/jpeg;base64,/)
  const ersatzSpielstand = () => sql(`select to_jsonb(g) from spielstaende g where id='${ersatz.id}'`)
  const spielstandVorLogin = ersatzSpielstand()
  const zweitesGeraet = await browser.newContext(devices['iPhone 13'])
  try {
    const seite = await zweitesGeraet.newPage()
    await ersatz.anmelden(app.href, seite)
    await seite.waitForFunction((src) => {
      const bild = document.querySelector('.lobby-profilfoto img')
      return bild?.src === src && bild.naturalWidth > 0
    }, foto)
  } finally {
    await zweitesGeraet.close()
  }
  assert.equal(ersatzSpielstand(), spielstandVorLogin)
  const andereKonten = [host, gast1, gast2, gast3].map(({ id }) => `'${id}'`).join(',')
  assert.equal(sql(`select count(*) from charwali_profile where id in (${andereKonten}) and profilfoto is not null`), '0')
  console.log('Profilfoto nach erneuter Anmeldung in eigenständigem mobilen Browserprofil geladen')

  const bisherigeSitze = sitze()
  const ersatzHand = testhand(3, { [host.id]: 3 })
  const guthabenErsatz = () => Number(sql(`select spielstand->>'token' from spielstaende where id='${ersatz.id}'`))
  const vorher = guthabenErsatz()
  assert.equal(vorher, 100)
  assert.equal(sql(`select count(*) from charwali_sitzplaetze where spieler_id='${ersatz.id}'`), '0')
  await host.page.getByRole('timer', { name: /Rückmeldefrist/ }).waitFor({ timeout: 25000 })
  const rueckmeldefrist = Date.parse(stand().spielstatus.rueckmeldungen[host.id])
  assert.ok(rueckmeldefrist - Date.now() > 54000)
  await klick(ersatz.page, 'Für freien Platz melden')
  await ersatz.page.getByText(/^Für einen freien Platz vorgemerkt\./).waitFor()
  const wartestatus = () => sql(`select status from charwali_ersatzwarteliste
    where hand_id='${ersatzHand}' and spieler_id='${ersatz.id}'`)
  assert.equal(wartestatus(), 'wartet')
  assert.equal(guthabenErsatz(), vorher)
  for (const id of sitze().slice(1)) {
    await klick(nachfolgendeSpieler.find((person) => person.id === id).page, 'Nächste Karte aufdecken')
  }
  await warte(() => stand().phase === 'auswertung', 'Hand vor Fristablauf abgerechnet')
  assert.equal(stand().spielstatus.topf, 0)
  assert.equal(sitze()[0], host.id)
  assert.equal(wartestatus(), 'wartet')
  const alteBuchung = () => sql(`select jsonb_agg(to_jsonb(b) order by runde) from charwali_gebuehrenbuchungen b
    where hand_id='${ersatzHand}'`)
  const buchung = alteBuchung()
  assert.ok(buchung)
  await ersatz.page.getByText('Der Spieltisch ist bereit', { exact: true }).waitFor({ timeout: 70000 })
  await host.page.getByText('Dein Sitzplatz wurde freigegeben.', { exact: true }).waitFor()
  assert.ok(Date.now() >= rueckmeldefrist)
  assert.equal(wartestatus(), 'vermittelt')
  assert.deepEqual(sitze(), [ersatz.id, ...bisherigeSitze.slice(1)])
  assert.equal(guthabenErsatz(), vorher)
  assert.equal(alteBuchung(), buchung)
  const bildAmSitz = gast1.page.locator('.spieler').filter({ hasText: `Fristentest 4 ${suffix}` }).locator('img[src^="data:image/jpeg"]')
  await bildAmSitz.waitFor()
  assert.equal(await bildAmSitz.getAttribute('src'), foto)
  console.log('Fünf Sitzungen: Meldung gespeichert, 60 Sekunden abgelaufen, Ersatz am selben Sitz, Tisch automatisch offen')

  const neueBesetzung = [ersatz, gast1, gast2, gast3]
  assert.equal(sql(`select bereit from charwali_sitzplaetze where spieler_id='${ersatz.id}'`), 't')
  await ersatz.page.getByRole('button', { name: 'Nicht mehr bereit', exact: true }).first().waitFor()
  await Promise.all(nachfolgendeSpieler.map(({ page }) => klick(page, 'Bereit')))
  assert.equal(guthabenErsatz(), vorher)
  const geber = neueBesetzung.find(({ id }) => id === stand().kartengeber_id)
  assert.ok(geber)
  await klick(geber.page, 'Karten verteilen')
  await warte(() => stand().phase === 'verteilen', 'Aufnahme der nächsten Hand')
  assert.equal(guthabenErsatz(), vorher - 5)
  assert.equal(alteBuchung(), buchung)
  console.log('Ersatzguthaben erst beim nächsten Austeilen einmalig um 5 Token reduziert')

  // Remove every seated browser, start a fresh test hand, and let real
  // time elapse for all four independent 15-second turns.
  const guthaben = sql(`select jsonb_agg(spielstand order by id) from spielstaende where id in
    (${sitze().map((id) => `'${id}'`).join(',')})`)
  await Promise.all([host, ...neueBesetzung].map(({ context }) => context.close()))
  const offlineHand = testhand(0)
  const begann = Date.now()
  await warte(() => stand().phase === 'bereit', 'Abbruch ohne Browser', 72000)
  assert.ok(Date.now() - begann >= 59000)
  assert.equal(sitze().filter((id) => id === 'frei').length, 4)
  assert.equal(sql(`select brutto||'|'||gebuehr||'|'||grund from charwali_gebuehrenbuchungen where hand_id='${offlineHand}'`),
    '20|20|alle_aufdeckfristen_versaeumt')
  assert.equal(sql(`select jsonb_agg(spielstand order by id) from spielstaende where id in
    (${neueBesetzung.map(({ id }) => `'${id}'`).join(',')})`), guthaben)
  assert.ifError(workerfehler)
  console.log('Alle Browser geschlossen: vier reale Fristen, Resttopf einmal verbucht, Sitze frei, Guthaben erhalten')
} finally {
  clearInterval(scheduler)
  await Promise.all([browser.close(), safari?.close()])
}
