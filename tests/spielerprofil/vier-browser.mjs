import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdir } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { vergleichePacks } from '../../src/spielregeln.js'

const { chromium, devices } = createRequire(import.meta.url)('playwright-core')
const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
for (const url of [api, app]) assert.equal(url.hostname, '127.0.0.1')
const db = process.env.CHARWALI_TEST_DB_CONTAINER
assert.ok(db)
const sql = (query) => execFileSync('docker', [
  'exec', db, 'psql', '-X', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query,
], { encoding: 'utf8' }).trim()

const pw = 'Charwali-Nur-Lokal-2026!'
const daten = [
  { original: 'Nasir60', name: 'نصیر', code: 'AF', dir: 'rtl' },
  { original: 'Élodie 19', name: 'Élodie 19', code: 'FR', dir: 'ltr' },
  { original: 'پښتو ۱۲', name: 'پښتو ۱۲', code: 'PK', dir: 'rtl' },
  { original: 'Müller & Co. 7', name: 'Müller & Co. 7', code: 'DE', dir: 'ltr' },
]
const tischId = sql('select id from charwali_tische where tisch_nummer=3 and not wartung')
assert.match(tischId, /^[0-9a-f-]{36}$/)
assert.equal(sql('select count(*) from charwali_profile'), '0')
const spiel = () => JSON.parse(sql(
  `select row_to_json(s) from charwali_spiele s where tisch_id='${tischId}'`,
) || 'null')
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click()
const profil = (page) => page.getByRole('form', { name: 'Profil bearbeiten' })
const session = (page) => page.evaluate(() => JSON.parse(sessionStorage.getItem(
  Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token')),
)))
const pruefeName = async (basis, name, richtung) => {
  const bdi = basis.locator('bdi').getByText(name, { exact: true })
  await bdi.waitFor()
  assert.equal(await bdi.evaluate((el) => getComputedStyle(el).direction), richtung)
  assert.equal(await bdi.evaluate((el) => el.getAttribute('dir')), 'auto')
}
const warteAuf = async (test) => {
  for (let i = 0; i < 150; i++) {
    if (await test()) return
    await new Promise((resolve) => setTimeout(resolve, 100))
  }
  assert.fail('Zeitlimit beim Phasenwechsel')
}

const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage'],
})
const screenshots = process.env.CHARWALI_TEST_SCREENSHOTS
if (screenshots) await mkdir(screenshots, { recursive: true })
const aufnahme = async (page, name) => {
  if (screenshots) await page.screenshot({ path: `${screenshots}/${name}.png`, fullPage: true })
}
const spieler = []
const profilOeffnen = async (page) => {
  await klick(page, 'Profil bearbeiten')
  return profil(page).getByLabel('Spielername', { exact: true })
}
const speichern = async (page, name, code) => {
  const eingabe = await profilOeffnen(page)
  await eingabe.fill(name)
  if (code) await profil(page).getByLabel('Land und Flagge').selectOption(code)
  await klick(page, 'Speichern')
}
const profilRpc = async (page, name, code) => {
  const { access_token } = await session(page)
  return fetch(new URL('/rest/v1/rpc/charwali_profil_speichern', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${access_token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ p_spieler_name: name, p_land_code: code }),
  })
}
const ueberlaufPruefen = async (page) => assert.ok(await page.evaluate(() =>
  document.documentElement.scrollWidth <= window.innerWidth))

testlauf: try {
  for (const [index, datenSatz] of daten.entries()) {
    const geraet = [null, null, devices['iPhone 13'], devices['Pixel 7']][index]
    const context = await browser.newContext({ ...geraet, defaultBrowserType: 'chromium' })
    const page = await context.newPage()
    const email = `profil${index}@example.com`
    await page.goto(app.href)
    await page.getByRole('button', { name: 'Konto erstellen', exact: true }).click()
    const eingabe = page.getByPlaceholder('Spielername')
    await eingabe.fill(datenSatz.original)
    assert.equal(await eingabe.evaluate((el) => getComputedStyle(el).direction), datenSatz.original === datenSatz.name ? datenSatz.dir : 'ltr')
    await page.getByPlaceholder('E-Mail').fill(email)
    await page.getByPlaceholder('Passwort').fill(pw)
    await page.getByRole('checkbox', { name: /mindestens 18/ }).check()
    await page.getByRole('checkbox', { name: /Ich akzeptiere die Nutzungsbedingungen/ }).check()
    await klick(page, 'Registrieren')
    await button(page, 'Profil bearbeiten').waitFor()
    const { user: { id } } = await session(page)
    spieler.push({ ...datenSatz, page, id, email })
    await pruefeName(page.locator('.spielehalle'), datenSatz.original, datenSatz.original === datenSatz.name ? datenSatz.dir : 'ltr')
  }

  const erster = spieler[0]
  const urspruenglicheGuthaben = () => sql('select jsonb_agg(to_jsonb(s) order by id) from public.spielstaende s')
  const startguthaben = urspruenglicheGuthaben()
  await klick(erster.page, 'Abmelden')
  await erster.page.getByPlaceholder('Spielername').fill('Nasir60')
  await erster.page.getByPlaceholder('E-Mail').fill(erster.email)
  await erster.page.getByPlaceholder('Passwort').fill(pw + '-falsch')
  await klick(erster.page, 'Anmelden')
  await erster.page.getByText(/^Anmeldung abgelehnt/).waitFor()
  assert.equal(await session(erster.page), null)
  await erster.page.getByPlaceholder('Passwort').fill(pw)
  await klick(erster.page, 'Anmelden')
  await erster.page.getByText(/^Angemeldet als: Nasir60$/).waitFor()
  await erster.page.getByText('Dein Guthaben: 100 Token', { exact: true }).waitFor()
  assert.equal(urspruenglicheGuthaben(), startguthaben)
  assert.equal(sql('select count(*) from auth.users'), '4')
  const konto = `set request.jwt.claim.sub = '${erster.id}';`
  sql(`insert into charwali_administratoren values ('${erster.id}');
       insert into charwali_infovideo(spieler_id,abschnitt) values ('${erster.id}',4);
       ${konto}
       select charwali_infovideo_drehen(), charwali_gluecksrad_drehen(gen_random_uuid());`)
  const bestand = () => sql(`select jsonb_build_array(
    (select to_jsonb(u) from auth.users u where id='${erster.id}'),
    (select to_jsonb(s) from spielstaende s where id='${erster.id}'),
    (select to_jsonb(a) from charwali_administratoren a where spieler_id='${erster.id}'),
    (select to_jsonb(v) from charwali_infovideo v where spieler_id='${erster.id}'),
    (select jsonb_agg(to_jsonb(g)) from charwali_gluecksrad_gewinne g where spieler_id='${erster.id}')
  )`)
  const vorher = bestand()
  const warten = () => sql(`${konto} select charwali_gluecksrad_status()->>'naechsterDreh'`)
  const wartezeit = warten()
  const entwurf = await profilOeffnen(erster.page)
  await entwurf.fill('Wird nicht gespeichert')
  await klick(erster.page, 'Abbrechen')
  await pruefeName(erster.page.locator('.spielehalle'), erster.original, 'ltr')

  for (const name of ['', '   ', 'Name\u202e', 'Name\u200b', 'ÉLODIE 19', 'E\u0301LODIE 19']) {
    await speichern(erster.page, name)
    if (name) await profil(erster.page).getByRole('alert').waitFor()
    assert.equal(sql(`select spieler_name from charwali_profile where id='${erster.id}'`), erster.original)
    await klick(erster.page, 'Abbrechen')
  }
  for (const name of ['Мария 5', '林 小明', '田中かな', '김하늘', 'अंजलि', 'می\u200cروم', '<img src=x onerror=alert(1)>']) {
    await speichern(erster.page, name)
    await pruefeName(erster.page.locator('.spielehalle'), name, name.startsWith('می') ? 'rtl' : 'ltr')
    assert.equal(await erster.page.locator('img[src="x"]').count(), 0)
  }

  for (const eintrag of spieler) {
    const { page, name, code, dir } = eintrag
    await speichern(page, name, code)
    await pruefeName(page.locator('.spielehalle'), name, dir)
    const land = new Intl.DisplayNames(['de'], { type: 'region' }).of(code)
    await page.getByText(land, { exact: false }).first().waitFor()
    await ueberlaufPruefen(page)
  }
  const landAnzeige = erster.page.locator('.spielerland').getByText('Afghanistan', { exact: true })
  await landAnzeige.waitFor()
  await speichern(erster.page, erster.name, 'DE')
  await erster.page.locator('.spielerland').getByText('Deutschland', { exact: true }).waitFor()
  assert.equal(await landAnzeige.count(), 0)
  await speichern(erster.page, erster.name, erster.code)
  await landAnzeige.waitFor()
  assert.ok(await erster.page.evaluate(async () => {
    const [schrift] = await document.fonts.load('16px "Charwali Noto Sans Arabic"', 'نصیر')
    return schrift?.status === 'loaded'
  }))
  assert.equal(bestand(), vorher)
  assert.equal(warten(), wartezeit)
  assert.equal(sql('select count(*) from auth.users'), '4')

  await klick(erster.page, 'Abmelden')
  await erster.page.getByPlaceholder('E-Mail').fill(erster.email)
  await erster.page.getByPlaceholder('Passwort').fill(pw)
  const nameBeiAnmeldung = erster.page.getByPlaceholder('Spielername')
  assert.equal(await nameBeiAnmeldung.inputValue(), erster.name)
  await nameBeiAnmeldung.fill(spieler[1].name)
  await klick(erster.page, 'Anmelden')
  await erster.page.getByText('Der Spielername passt nicht zu diesem Konto.', { exact: true }).waitFor()
  assert.equal(await session(erster.page), null)
  assert.equal(await erster.page.getByText(/^Angemeldet als:/).count(), 0)
  await erster.page.reload()
  await button(erster.page, 'Anmelden').waitFor()
  assert.equal(await session(erster.page), null)
  assert.equal(await nameBeiAnmeldung.inputValue(), erster.name)
  await erster.page.getByPlaceholder('E-Mail').fill(erster.email)
  await erster.page.getByPlaceholder('Passwort').clear()
  await klick(erster.page, 'Anmelden')
  assert.equal(await erster.page.getByPlaceholder('Passwort').evaluate((feld) => feld.validity.valueMissing), true)
  assert.equal(await session(erster.page).catch(() => null), null)
  await erster.page.getByPlaceholder('Passwort').fill(pw + '-falsch')
  await klick(erster.page, 'Anmelden')
  await erster.page.getByText('Anmeldung abgelehnt. Bitte prüfe die E-Mail-Adresse deines Spielerkontos und dein Passwort.', { exact: true }).waitFor()
  assert.equal(await session(erster.page).catch(() => null), null)
  await erster.page.getByPlaceholder('Passwort').fill(pw)
  await klick(erster.page, 'Anmelden')
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  assert.equal((await session(erster.page)).user.id, erster.id)
  const erwartetesGuthaben = sql(`select spielstand->>'token' from spielstaende where id='${erster.id}'`)
  await erster.page.getByText(`Dein Guthaben: ${erwartetesGuthaben} Token`, { exact: true }).waitFor()
  await erster.page.reload()
  await erster.page.getByText(`Dein Guthaben: ${erwartetesGuthaben} Token`, { exact: true }).waitFor()
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  await aufnahme(spieler[2].page, 'lobby-mobil')

  const fotoBestand = () => sql('select jsonb_agg(to_jsonb(s) order by id) from public.spielstaende s')
  const guthabenVorFotos = fotoBestand()
  const avatar = (page) => page.locator('.lobby-profilfoto')
  const fotoZuweisen = async (page, farbe) => {
    const png = await page.evaluate((farbe) => {
      const canvas = document.createElement('canvas')
      canvas.width = canvas.height = 8
      const kontext = canvas.getContext('2d')
      kontext.fillStyle = farbe
      kontext.fillRect(0, 0, canvas.width, canvas.height)
      return canvas.toDataURL('image/png').split(',')[1]
    }, farbe)
    await klick(page, 'Profilbild ändern')
    await avatar(page).locator('input[type=file]').setInputFiles({
      name: 'profil.png', mimeType: 'image/png', buffer: Buffer.from(png, 'base64'),
    })
    await page.getByRole('dialog').getByRole('button', { name: 'Speichern' }).click()
    await page.getByText('Dein Profilfoto wurde gespeichert.', { exact: true }).waitFor()
    return avatar(page).getByRole('img', { name: 'Mein Profilfoto' }).getAttribute('src')
  }
  for (const { page, email, id, name, dir } of spieler) {
    await klick(page, 'Abmelden')
    await page.getByPlaceholder('Spielername').fill(name)
    await page.getByPlaceholder('E-Mail').fill(email)
    await page.getByPlaceholder('Passwort').fill(pw)
    await klick(page, 'Anmelden')
    await pruefeName(page.locator('.spielehalle'), name, dir)
    await avatar(page).getByRole('img', { name: 'Standard-Profilbild' }).waitFor()
    assert.equal((await session(page)).user.id, id)
    const kontostand = sql(`select spielstand->>'token' from spielstaende where id='${id}'`)
    await page.getByText(`Dein Guthaben: ${kontostand} Token`, { exact: true }).waitFor()
    assert.equal(await page.getByText(email, { exact: true }).count(), 0)
  }
  const fotoAlt = await fotoZuweisen(erster.page, '#ff0000')
  await erster.page.reload()
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  assert.equal(await avatar(erster.page).getByRole('img', { name: 'Mein Profilfoto' }).getAttribute('src'), fotoAlt)
  const fotoNeu = await fotoZuweisen(erster.page, '#00ff00')
  assert.notEqual(fotoNeu, fotoAlt)
  await klick(erster.page, 'Profilbild ändern')
  await klick(erster.page, 'Profilfoto entfernen')
  await erster.page.getByRole('dialog').getByRole('button', { name: 'Speichern' }).click()
  await avatar(erster.page).getByRole('img', { name: 'Standard-Profilbild' }).waitFor()
  assert.equal(sql(`select profilfoto is null from public.charwali_profile where id='${erster.id}'`), 't')
  await erster.page.reload()
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  await avatar(erster.page).getByRole('img', { name: 'Standard-Profilbild' }).waitFor()
  assert.equal(await avatar(erster.page).getByRole('img', { name: 'Mein Profilfoto' }).count(), 0)

  spieler[1].foto = await fotoZuweisen(spieler[1].page, '#0000ff')
  spieler[2].foto = await fotoZuweisen(spieler[2].page, '#ff00ff')
  assert.notEqual(spieler[1].foto, spieler[2].foto)
  await klick(spieler[1].page, 'Abmelden')
  await spieler[1].page.getByPlaceholder('E-Mail').fill(spieler[1].email)
  await spieler[1].page.getByPlaceholder('Passwort').fill(pw)
  await klick(spieler[1].page, 'Anmelden')
  assert.equal(await avatar(spieler[1].page).getByRole('img', { name: 'Mein Profilfoto' }).getAttribute('src'), spieler[1].foto)
  assert.equal(fotoBestand(), guthabenVorFotos)

  // Ein fremder impliziter Auth-Link darf die Sitzung dieses Tabs nicht ersetzen.
  const fremdeSitzung = await session(erster.page)
  const url = new URL(app)
  url.hash = new URLSearchParams({ access_token: fremdeSitzung.access_token, refresh_token: fremdeSitzung.refresh_token })
  await spieler[3].page.goto(url.href)
  await pruefeName(spieler[3].page.locator('.spielehalle'), spieler[3].name, spieler[3].dir)
  assert.equal((await session(spieler[3].page)).user.id, spieler[3].id)
  await spieler[3].page.goto(app.href)
  assert.equal(new Set(await Promise.all(spieler.map(async ({ page }) => (await session(page)).user.id))).size, 4)
  // Gleicher Browserkontext, zweiter Tab: kein Kontowechsel durch Auth-Broadcasts.
  const nachbarTab = await erster.page.context().newPage()
  await nachbarTab.goto(app.href)
  await nachbarTab.getByPlaceholder('Spielername').fill(spieler[3].name)
  await nachbarTab.getByPlaceholder('E-Mail').fill(spieler[3].email)
  await nachbarTab.getByPlaceholder('Passwort').fill(pw)
  await klick(nachbarTab, 'Anmelden')
  await pruefeName(nachbarTab.locator('.spielehalle'), spieler[3].name, spieler[3].dir)
  assert.equal((await session(nachbarTab)).user.id, spieler[3].id)
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  await klick(nachbarTab, 'Abmelden')
  const letzterSpieler = nachbarTab.locator('.anmeldung p').filter({ hasText: 'Zuletzt angemeldet als:' })
  await pruefeName(letzterSpieler, spieler[3].name, spieler[3].dir)
  await nachbarTab.reload()
  await pruefeName(letzterSpieler, spieler[3].name, spieler[3].dir)
  assert.equal(await nachbarTab.getByPlaceholder('Passwort').inputValue(), '')
  const gespeichert = await nachbarTab.evaluate(() => JSON.parse(localStorage.getItem('charwali-letzter-spieler')))
  assert.deepEqual(Object.keys(gespeichert).sort(), ['angemeldetAm', 'foto', 'kennung', 'name'])
  await nachbarTab.getByPlaceholder('Spielername').fill(spieler[1].name)
  await nachbarTab.getByPlaceholder('E-Mail').fill(spieler[1].email)
  await nachbarTab.getByPlaceholder('Passwort').fill(pw)
  await klick(nachbarTab, 'Anmelden')
  await pruefeName(nachbarTab.locator('.spielehalle'), spieler[1].name, spieler[1].dir)
  await klick(nachbarTab, 'Abmelden')
  await pruefeName(letzterSpieler, spieler[1].name, spieler[1].dir)
  await nachbarTab.close()
  await pruefeName(erster.page.locator('.spielehalle'), erster.name, erster.dir)
  assert.equal((await session(erster.page)).user.id, erster.id)
  console.log('PASS freiwillige Fotos, Änderung, Entfernung, vier Anmeldungen, Auth-Link-Schutz und vollständiger Guthabenvergleich')

  // Direkte API-Schreibversuche müssen dieselben Regeln einhalten.
  for (const [name, code] of [['', 'AF'], ['A\u200bB', 'AF'], ['A\u202eB', 'AF'], ['ÉLODIE 19', 'AF'], ['Gültig', 'ZZ']]) {
    const antwort = await profilRpc(erster.page, name, code)
    assert.equal(antwort.ok, false, name)
  }
  const konkurrierend = await Promise.all([
    profilRpc(erster.page, 'Straße Nord', 'AF'),
    profilRpc(spieler[1].page, 'STRASSE NORD', 'FR'),
  ])
  assert.equal(konkurrierend.filter(({ ok }) => ok).length, 1)
  assert.equal((await konkurrierend.find(({ ok }) => !ok).json()).code, '23505')
  for (const { page, name, code, dir } of spieler.slice(0, 2)) {
    await page.reload()
    await speichern(page, name, code)
    await pruefeName(page.locator('.spielehalle'), name, dir)
  }

  for (const { page, id } of spieler) {
    await klick(page, 'Tisch 3-A')
    await klick(page, 'Spiel betreten')
    await page.locator('.tisch').waitFor()
    assert.equal(await button(page, 'Profil bearbeiten').count(), 0)
    const antwort = await profilRpc(page, 'Unzulässig am Tisch', 'AF')
    assert.match((await antwort.json()).message, /verlasse zuerst/)
    assert.equal(sql(`select land_code from charwali_profile where id='${id}'`), spieler.find((p) => p.id === id).code)
    await klick(page, 'Bereit')
  }

  const sitze = new Map(sql(`select spieler_id,platz_nummer from charwali_sitzplaetze
    where tisch_id='${tischId}' order by platz_nummer`).split('\n').map((zeile) => zeile.split('|')))
  for (const { page, id } of spieler) {
    for (const { id: andereId, name, dir } of spieler) {
      const index = (Number(sitze.get(andereId)) - Number(sitze.get(id)) + 4) % 4
      const sitz = page.locator(`.spieler.${['unten', 'rechts', 'oben', 'links'][index]}`)
      await pruefeName(sitz.locator('h3'), name, dir)
      const foto = spieler.find(({ id }) => id === andereId).foto
      if (foto) await sitz.locator(`img[src="${foto}"]`).waitFor()
      else await sitz.getByRole('img', { name: 'Standard-Profilbild' }).waitFor()
    }
    assert.equal(await page.locator('.tisch').evaluate((el) => getComputedStyle(el).direction), 'ltr')
  }
  await aufnahme(spieler[3].page, 'tisch-mobil')

  do {
    const revision = spiel()?.spielstatus.revision
    await klick(erster.page, '4 Karten ziehen')
    await warteAuf(() => spiel()?.spielstatus.revision !== revision)
  } while (spiel().phase === 'bereit')
  const nachZiehung = spiel()
  const gezogeneIds = nachZiehung.spielstatus.ziehungen.map(({ spielerId }) => spielerId)
  assert.ok(gezogeneIds.length > 0)
  for (const { page } of spieler) {
    // Nach einem Gleichstand zeigt der Tisch nur die zuletzt gezogenen Karten.
    for (const id of gezogeneIds) {
      const { name, dir } = spieler.find((eintrag) => eintrag.id === id)
      await pruefeName(page.locator('.ziehkarten'), name, dir)
    }
  }
  const geber = spieler.find(({ id }) => id === nachZiehung.kartengeber_id)
  for (const { page } of spieler) await pruefeName(page.locator('.kartengeber-anzeige'), geber.name, geber.dir)
  await klick(geber.page, 'Karten verteilen')
  await pruefeName(erster.page.locator('.tisch-mitte p').filter({ hasText: 'verteilt die Karten' }), geber.name, geber.dir)
  if (process.argv.includes('--profilfoto')) {
    await warteAuf(() => spiel().phase === 'verteilen')
    assert.equal(sql(`select count(*) from public.charwali_spieler_karten where tisch_id='${tischId}'`), '4')
    console.log('PASS vier Tischbeitritte, Fotozuordnung, Kartengeber und Karten verteilt')
    break testlauf
  }

  // The four real browsers share one server-side sorting deadline.
  await Promise.all(spieler.map(async ({ page, id }) => {
    await page.getByRole('heading', { name: 'Deine vier Packs' }).waitFor()
    const karten = JSON.parse(sql(`select karten from charwali_spieler_karten where tisch_id='${tischId}' and spieler_id='${id}'`))
    const start = id === erster.id ? 1 : 0
    const packs = Array.from({ length: 4 }, (_, n) => karten.slice(start + n * 3, start + n * 3 + 3))
    packs.sort((a, b) => vergleichePacks(b, a))
    for (const [index, pack] of packs.entries()) {
      const zielfeld = page.locator('.pack-feld').nth(index)
      for (const karte of pack) {
        const name = `${karte.name} ${karte.farbe}`
        await page.locator('.eigene-hand').getByRole('button', { name, exact: true }).dragTo(zielfeld)
        await zielfeld.locator('.pack-karten').getByRole('button', { name, exact: true }).waitFor()
      }
    }
    await klick(page, 'Letzte Karte ablegen')
    await klick(page, 'Runden starten')
  }))

  await warteAuf(() => spiel().phase === 'runde')
  for (let runde = 0; runde < 4; runde++) {
    for (let pos = 0; pos < 4; pos++) {
      const status = spiel().spielstatus
      assert.equal(status.aufdeckPosition, pos)
      const aufdecker = spieler.find(({ id }) => id === status.aufdeckReihenfolge[pos])
      const aufdecken = button(aufdecker.page, pos ? 'Nächste Karte aufdecken' : 'Erste Karte aufdecken')
      await aufdecken.waitFor()
      await pruefeName(aufdecker.page.locator('.statusbereich p').filter({ hasText: 'deckt auf' }), aufdecker.name, aufdecker.dir)
      await aufdecken.click()
      await warteAuf(() => spiel().spielstatus.revision > status.revision)
    }
    const ergebnis = spiel().spielstatus.rundeErgebnisse[runde]
    const sieger = spieler.find(({ id }) => id === ergebnis.gewinnerId)
    assert.ok(sieger, 'Der Rundengewinner muss einem der vier Konten entsprechen.')
    await Promise.all(spieler.map(async ({ page }) => {
      await pruefeName(page.locator('.statusbereich p').filter({ hasText: 'gewinnt' }), sieger.name, sieger.dir)
      await pruefeName(page.locator('.spieler-titel-aktiv'), sieger.name, sieger.dir)
    }))
  }
  assert.equal(spiel().phase, 'auswertung')

  await aufnahme(spieler[2].page, 'gewinner-mobil')
  console.log('Vier unabhängige Chromium-Sitzungen: Registrierung, Profil, Anmeldung, Sitzpositionen, Kartengeber, Aufdecken und Gewinner geprüft.')
} finally {
  await browser.close()
}
