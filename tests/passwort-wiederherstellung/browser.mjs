import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { chromium } from 'playwright-core'

const app = new URL(process.env.CHARWALI_TEST_APP)
const api = new URL(process.env.CHARWALI_TEST_API)
const mailpit = new URL(process.env.CHARWALI_TEST_MAILPIT)
const db = process.env.CHARWALI_TEST_DB_CONTAINER
const dbPort = process.env.CHARWALI_TEST_DB_PORT ?? '5432'
const serviceKey = process.env.CHARWALI_TEST_SERVICE_KEY
for (const url of [app, api, mailpit]) assert.equal(url.hostname, '127.0.0.1')
assert.match(db ?? '', /^charwali-.*test.*-db$/)
assert.match(dbPort, /^\d+$/)
assert.ok(serviceKey)

const sql = (query) => execFileSync('docker',
  ['exec', db, 'psql', '-X', '-qAt', '-U', 'postgres', '-p', dbPort, '-v', 'ON_ERROR_STOP=1', '-c', query],
  { encoding: 'utf8' }).trim()
const auth = (route, body, key = 'lokaler-test') => fetch(new URL('/auth/v1/' + route, api), {
  method: 'POST',
  headers: { apikey: key, authorization: 'Bearer ' + key, 'content-type': 'application/json' },
  body: JSON.stringify(body),
})
const browser = await chromium.launch({ executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium' })
const email = `wiederherstellung-${randomUUID()}@example.test`
const alteVersion = `alt-${randomUUID()}`
const neueVersion = `neu-${randomUUID()}`
const statusText = 'Wenn zu dieser E-Mail-Adresse ein Konto gehört, erhältst du einen Link zum Zurücksetzen. Prüfe auch den Spam-Ordner.'
const linkFehler = /ungültig, abgelaufen oder wurde bereits verwendet/
const button = (page, name) => page.getByRole('button', { name, exact: true })
const zugestellteMails = new Set()

async function seite(viewport) {
  const kontext = await browser.newContext({ viewport, serviceWorkers: 'block' })
  return kontext.newPage()
}

async function layout(page) {
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1))
}

async function anfordern(page, adresse) {
  await page.goto(app.href)
  await button(page, 'Passwort vergessen?').click()
  await page.getByLabel('E-Mail für den Wiederherstellungslink').fill(adresse)
  const antwort = page.waitForResponse((response) =>
    new URL(response.url()).pathname === '/auth/v1/recover' && response.request().method() === 'POST')
  await button(page, 'Wiederherstellungslink anfordern').click()
  await page.getByText(statusText, { exact: true }).waitFor()
  await layout(page)
  const ergebnis = await antwort
  assert.ok(ergebnis.ok)
  return ergebnis.json()
}

async function empfang() {
  const bis = Date.now() + 15000
  while (Date.now() < bis) {
    const liste = await (await fetch(new URL('/api/v1/messages', mailpit))).json()
    const kopf = liste.messages.find((m) =>
      m.To.some((ziel) => ziel.Address === email) && !zugestellteMails.has(m.ID))
    if (kopf) {
      zugestellteMails.add(kopf.ID)
      const nachricht = await (await fetch(new URL('/api/v1/message/' + kopf.ID, mailpit))).json()
      const href = nachricht.HTML?.match(/<a href="([^"]+)"/)?.[1]?.replaceAll('&amp;', '&')
      assert.ok(href, 'Testmail enthält keinen Wiederherstellungslink.')
      const link = new URL(href)
      assert.equal(link.origin, app.origin)
      assert.equal(link.searchParams.get('passwort'), 'neu')
      assert.ok(new URLSearchParams(link.hash.slice(1)).get('token_hash'))
      return link
    }
    await new Promise((resolve) => setTimeout(resolve, 250))
  }
  throw new Error('Wiederherstellungsmail kam im lokalen SMTP-Postfach nicht an.')
}
async function linkOeffnen(page, link) {
  try {
    await page.goto(link.href)
  } catch {
    throw new Error('Wiederherstellungsseite konnte nicht geöffnet werden.')
  }
  await page.getByLabel('Neues Passwort', { exact: true }).waitFor()
  assert.equal(new URL(page.url()).hash, '')
  assert.equal(await button(page, 'Anmelden').count(), 0)
  await layout(page)
}
async function fuellen(page, passwort, bestaetigung = passwort) {
  await page.getByLabel('Neues Passwort', { exact: true }).fill(passwort)
  await page.getByLabel('Neues Passwort bestätigen', { exact: true }).fill(bestaetigung)
  await button(page, 'Passwort speichern').click()
}

try {
  const konto = await auth('admin/users', {
    email, password: alteVersion, role: 'authenticated', email_confirm: true,
  }, serviceKey)
  assert.ok(konto.ok)
  const { id } = await konto.json()
  assert.match(id, /^[\da-f-]{36}$/)
  sql(`insert into public.charwali_profile(id,spieler_name,land_code,profilfoto)
      values ('${id}','ضعیف ${id.slice(0, 8)}','AF','data:image/jpeg;base64,/9j/2Q==');`)
  sql(`update public.spielstaende set spielstand='{"token":137,"bestand":true}' where id='${id}';`)
  const bestand = () => sql(`select jsonb_build_object(
    'konten', (select jsonb_agg(id order by id) from auth.users),
    'profile', (select jsonb_agg(to_jsonb(p) order by p.id) from public.charwali_profile p),
    'guthaben', (select jsonb_agg(to_jsonb(g) order by g.id) from public.spielstaende g),
    'gebuehren', (select count(*) from public.charwali_gebuehrenbuchungen));`)
  const vorher = bestand()
  assert.equal(JSON.parse(vorher).guthaben.find((g) => g.id === id).spielstand.token, 137)

  const desktop = await seite({ width: 1440, height: 900 })
  const unbekannt = `unbekannt-${randomUUID()}@example.test`
  const bekannteAntwort = await anfordern(desktop, email)
  const link = await empfang()
  const unbekannteAntwort = await anfordern(desktop, unbekannt)
  assert.deepEqual(unbekannteAntwort, bekannteAntwort)
  const liste = await (await fetch(new URL('/api/v1/messages', mailpit))).json()
  assert.ok(!liste.messages.some((m) => m.To.some((ziel) => ziel.Address === unbekannt)))
  console.log('PASS Registrierte und unbekannte Adresse: gleiche Anzeige und API-Antwort')

  const tablet = await seite({ width: 810, height: 1080 })
  let pruefungen = 0
  tablet.on('request', (r) => {
    if (new URL(r.url()).pathname === '/auth/v1/verify') pruefungen++
  })
  await linkOeffnen(tablet, link)
  await tablet.close()
  assert.equal(pruefungen, 0)
  console.log('PASS Link kann zunächst auf dem Tablet geöffnet werden, ohne ihn zu verbrauchen')

  const mobil = await seite({ width: 320, height: 568 })
  await linkOeffnen(mobil, link)
  await fuellen(mobil, 'kurz')
  await mobil.getByRole('alert').getByText(/mindestens 12 Zeichen/).waitFor()
  await fuellen(mobil, neueVersion, neueVersion + 'x')
  await mobil.getByRole('alert').getByText(/stimmen nicht überein/).waitFor()
  await fuellen(mobil, neueVersion)
  await mobil.getByRole('status').getByText(/Dein Passwort wurde geändert/).waitFor()
  assert.equal(await mobil.evaluate(() => Object.keys(sessionStorage).some((key) => key.endsWith('-auth-token'))), false)
  assert.equal(bestand(), vorher)

  const altLogin = await auth('token?grant_type=password', { email, password: alteVersion })
  assert.equal(altLogin.status, 400)
  const neuLogin = await auth('token?grant_type=password', { email, password: neueVersion })
  assert.ok(neuLogin.ok)
  assert.equal((await neuLogin.json()).user.id, id)
  await mobil.getByRole('link', { name: 'Zur Anmeldung' }).click()
  await mobil.getByPlaceholder('Spielername').fill(`ضعیف ${id.slice(0, 8)}`)
  await mobil.getByPlaceholder('E-Mail').fill(email)
  await mobil.getByPlaceholder('Passwort').fill(neueVersion)
  await button(mobil, 'Anmelden').click()
  await mobil.getByText(/Dein Guthaben: 137 Token/).waitFor()
  assert.equal(bestand(), vorher)
  console.log('PASS Gültiger Link, Passwortbestätigung, Neuanmeldung und vollständiger Konten-, Profil- und Guthabenvergleich')

  await linkOeffnen(desktop, link)
  await fuellen(desktop, neueVersion + '-zweiter-versuch')
  await desktop.getByRole('alert').getByText(linkFehler).waitFor()
  assert.equal(await button(desktop, 'Passwort speichern').count(), 0)

  await anfordern(desktop, email)
  const abgelaufen = await empfang()
  sql(`update auth.users set recovery_sent_at=clock_timestamp()-interval '2 days' where id='${id}';`)
  await linkOeffnen(mobil, abgelaufen)
  const ablaufAntwort = mobil.waitForResponse((response) =>
    new URL(response.url()).pathname === '/auth/v1/verify' && response.request().method() === 'POST')
  await fuellen(mobil, neueVersion + '-abgelaufener-versuch')
  const ablauf = await ablaufAntwort
  assert.equal(ablauf.status(), 403)
  const ablaufFehler = await ablauf.json()
  assert.equal(ablaufFehler.code ?? ablaufFehler.error_code, 'otp_expired')
  await mobil.getByRole('alert').getByText(linkFehler).waitFor()
  assert.equal(await button(mobil, 'Passwort speichern').count(), 0)
  assert.ok((await auth('token?grant_type=password', { email, password: neueVersion })).ok)
  assert.equal(bestand(), vorher)
  await desktop.goto(new URL('/?passwort=neu', app).href)
  await desktop.getByRole('alert').getByText(linkFehler).waitFor()
  assert.equal(await button(desktop, 'Passwort speichern').count(), 0)
  console.log('PASS Verbrauchter, serverseitig abgelaufener und fehlender Link; keine Konto- oder Guthabenänderung')
} finally {
  await browser.close()
}
