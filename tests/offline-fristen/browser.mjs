import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { execFile, execFileSync } from 'node:child_process'
import { promisify } from 'node:util'
import { chromium } from 'playwright-core'

const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
const db = process.env.CHARWALI_TEST_DB_CONTAINER
const dbPort = process.env.CHARWALI_TEST_DB_PORT ?? '5432'
const serviceKey = process.env.CHARWALI_TEST_SERVICE_KEY
assert.equal(api.hostname, '127.0.0.1')
assert.equal(app.hostname, '127.0.0.1')
assert.match(db ?? '', /^charwali-.*test.*-db$/)
assert.match(dbPort, /^\d+$/)
assert.ok(serviceKey)

const befehl = (query) => ['exec', db, 'psql', '-X', '-q', '-U', 'postgres', '-p', dbPort, '-v', 'ON_ERROR_STOP=1', '-At', '-c', query]
const sql = (query) => execFileSync('docker', befehl(query), { encoding: 'utf8' }).trim()
const parallelSql = (query) => promisify(execFile)('docker', befehl(query), { encoding: 'utf8' })
const pausieren = (ms) => new Promise((resolve) => setTimeout(resolve, ms))
async function warten(pruefen, beschreibung, zeit = 20000) {
  const bis = Date.now() + zeit
  while (Date.now() < bis) {
    const ergebnis = await pruefen()
    if (ergebnis) return ergebnis
    await pausieren(250)
  }
  throw new Error('Zeitlimit: ' + beschreibung)
}

const tisch = sql('select id from charwali_tische where tisch_nummer=1 and not wartung')
assert.match(tisch, /^[\da-f-]{36}$/)
assert.equal(sql(`select count(spieler_id) from charwali_sitzplaetze where tisch_id='${tisch}'`), '0')
assert.equal(sql("select schedule from cron.job where active and jobname='charwali-fristen'"), '1 second')
const stand = () => JSON.parse(sql(`select coalesce((select row_to_json(s) from charwali_spiele s where tisch_id='${tisch}'),'null')`))
const sitz = (id) => sql(`select eintrittsnummer from charwali_sitzplaetze where tisch_id='${tisch}' and spieler_id='${id}'`)
const anzahl = () => Number(sql(`select count(spieler_id) from charwali_sitzplaetze where tisch_id='${tisch}'`))
const guthaben = (konten) => sql(`select spielstand->>'token' from spielstaende
  where id in (${konten.map(({ id }) => `'${id}'`).join(',')}) order by id`).split('\n').map(Number)
const gebuehr = (hand) => sql(`select count(*)||':'||coalesce(sum(gebuehr),0) from charwali_gebuehrenbuchungen where hand_id='${hand}'`)
const karten = () => sql(`select count(*)||':'||count(distinct k->>'id')
  from charwali_spieler_karten cross join jsonb_array_elements(karten) k where tisch_id='${tisch}'`)
const starten = () => chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--disable-background-timer-throttling'],
})
const button = (page, name) => page.getByRole('button', { name, exact: true })
const klick = (page, name) => button(page, name).click({ timeout: 15000 })

async function konto(n) {
  const email = `${randomUUID()}@example.com`
  const passwort = randomUUID()
  const name = `Offline ${n} ${email.slice(0, 6)}`
  const antwort = await fetch(new URL('/auth/v1/admin/users', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${serviceKey}`, apikey: serviceKey, 'content-type': 'application/json' },
    body: JSON.stringify({ email, password: passwort, role: 'authenticated', email_confirm: true }),
  })
  assert.ok(antwort.ok, await antwort.clone().text())
  const { id } = await antwort.json()
  assert.match(id, /^[\da-f-]{36}$/)
  sql(`insert into charwali_profile(id,spieler_name) values ('${id}','${name}')`)
  return { id, name, email, passwort }
}
async function anmelden(browser, person, mobil = false) {
  const kontext = await browser.newContext({ viewport: mobil ? { width: 390, height: 844 } : { width: 1280, height: 900 } })
  const seite = await kontext.newPage()
  await seite.goto(app.href)
  await seite.getByPlaceholder('Spielername').fill(person.name)
  await seite.getByPlaceholder('E-Mail').fill(person.email)
  await seite.getByPlaceholder('Passwort').fill(person.passwort)
  await klick(seite, 'Anmelden')
  await seite.waitForFunction(() => Object.keys(sessionStorage).some((k) =>
    k.endsWith('-auth-token') && JSON.parse(sessionStorage.getItem(k))?.access_token))
  return { ...person, kontext, seite }
}
async function beitreten(person) {
  try {
    await klick(person.seite, 'Tisch 1-A')
  } catch (error) {
    console.error(await person.seite.locator('main').innerText())
    throw error
  }
  await klick(person.seite, 'Spiel betreten')
  await warten(() => sitz(person.id), 'Sitz an Tisch 1-A')
  await klick(person.seite, 'Bereit')
  await button(person.seite, 'Nicht mehr bereit').waitFor({ timeout: 15000 })
}
async function ziehen(ersteSeite) {
  for (let versuch = 0; versuch < 8; versuch++) {
    const revision = stand()?.spielstatus?.revision
    await klick(ersteSeite, '4 Karten ziehen')
    const neu = await warten(() => {
      const spiel = stand()
      return spiel && spiel.spielstatus.revision !== revision ? spiel : null
    }, 'Ziehung abgeschlossen', 10000)
    if (neu?.phase === 'neuerGeber') return neu
  }
  throw new Error('Kein Kartengeber nach wiederholter Ziehung.')
}
async function verteilenRennen(person, spiel) {
  const taste = button(person.seite, 'Karten verteilen')
  await taste.waitFor()
  const jwt = await person.seite.evaluate(() => JSON.parse(sessionStorage.getItem(
    Object.keys(sessionStorage).find((key) => key.endsWith('-auth-token')))).access_token)
  const deadline = Date.parse(spiel.aktualisiert_am) + 15000
  await pausieren(Math.max(0, deadline - Date.now()))
  const anfrage = () => fetch(new URL('/rest/v1/rpc/charwali_spiel_aktion', api), {
    method: 'POST',
    headers: { authorization: `Bearer ${jwt}`, 'content-type': 'application/json' },
    body: JSON.stringify({ p_tisch_id: tisch, p_revision: spiel.spielstatus.revision, p_aktion: 'verteilen', p_argumente: {} }),
  })
  const resultate = await Promise.all([anfrage(), anfrage(), parallelSql('select public.charwali_fristen_abarbeiten()')])
  const manuell = await Promise.all(resultate.slice(0, 2).map((antwort) => antwort.json()))
  assert.ok(manuell.filter(({ erfolg }) => erfolg).length <= 1)
  await warten(() => stand()?.phase === 'verteilen', 'Verteilphase nach parallelen Anfragen')
  assert.equal(stand().spielstatus.revision, spiel.spielstatus.revision + 1)
  assert.equal(karten(), '52:52')
  assert.equal(gebuehr(spiel.spielstatus.handId), '0:0')
}

let browser = await starten()
try {
  const konten = await Promise.all(Array.from({ length: 4 }, (_, n) => konto(n + 1)))
  const personen = await Promise.all(konten.map((person, i) => anmelden(browser, person, i === 3)))
  for (const person of personen) await beitreten(person)
  assert.deepEqual(guthaben(konten), [100, 100, 100, 100])

  const alterSitz = sitz(personen[3].id)
  const letzteAktivitaet = () => sql(`select zuletzt_aktiv from charwali_sitzplaetze where spieler_id='${personen[3].id}'`)
  const vor = letzteAktivitaet()
  await personen[3].kontext.close()
  await pausieren(2500)
  personen[3] = await anmelden(browser, konten[3], true)
  await personen[3].seite.locator('.gemeinsamer-topf').waitFor()
  await warten(() => letzteAktivitaet() !== vor, 'Lebenszeichen nach vollständiger Neuanmeldung')
  assert.equal(sitz(personen[3].id), alterSitz)
  assert.equal(anzahl(), 4)
  console.log('PASS rechtzeitige Rückkehr aus neuem Browserkontext mit unveränderter Sitzkennung')

  const offlineSeit = Date.parse(letzteAktivitaet())
  await personen[3].kontext.close()
  await pausieren(Math.max(0, offlineSeit + 57000 - Date.now()))
  assert.equal(sitz(personen[3].id), alterSitz)
  await warten(() => !sitz(personen[3].id), 'automatische Freigabe nach 60 Sekunden', 12000)
  assert.ok(Date.now() - offlineSeit >= 60000)
  assert.equal(anzahl(), 3)
  assert.deepEqual(guthaben(konten), [100, 100, 100, 100])
  personen[3] = await anmelden(browser, konten[3], true)
  await beitreten(personen[3])
  console.log('PASS tatsächliche 60-Sekunden-Sitzfrist über pg_cron, ohne Einsatzbewegung')

  // Bereinigung darf Bereitschaft bei unveränderter Besetzung erhalten.
  const ersteHand = await ziehen(personen[0].seite)
  assert.equal(ersteHand.spielstatus.topf, 20)
  assert.equal(ersteHand.spielstatus.einsatzGebucht, true)
  assert.deepEqual(guthaben(konten), [95, 95, 95, 95])
  const sitzVorNeustart = sitz(konten[0].id)
  await browser.close()
  browser = await starten()
  const zurueck = await anmelden(browser, konten[0])
  await zurueck.seite.locator('.gemeinsamer-topf').getByText('20 Token', { exact: true }).waitFor()
  assert.equal(sitz(konten[0].id), sitzVorNeustart)
  assert.equal(stand().spielstatus.handId, ersteHand.spielstatus.handId)
  console.log('PASS tatsächlich gebuchter Topf nach Chromium-Neustart und erneuter Anmeldung')
  await browser.close()
  browser = null

  const verbreitet = await warten(() => {
    const spiel = stand()
    return spiel?.phase === 'verteilen' && spiel
  }, 'autonome Verteilung bei geschlossenem Chromium', 25000)
  assert.ok(Date.parse(verbreitet.aktualisiert_am) - Date.parse(ersteHand.aktualisiert_am) >= 15000)
  assert.equal(karten(), '52:52')
  assert.equal(verbreitet.spielstatus.topf, 20)
  assert.equal(anzahl(), 4)
  await warten(() => stand()?.phase === 'runde', 'Sortierfrist ohne Browser', 115000)
  await warten(() => stand()?.phase === 'bereit' && anzahl() === 0, 'Abschluss nach vier Aufdeckfristen', 85000)
  assert.equal(gebuehr(ersteHand.spielstatus.handId), '1:20')
  assert.deepEqual(guthaben(konten), [95, 95, 95, 95])
  assert.equal(stand().spielstatus.letzterAbbruch.handId, ersteHand.spielstatus.handId)
  console.log('PASS ohne Chromium: 15-Sekunden-Verteilung, echte Sortier- und Aufdeckfristen, eine Gebührenbuchung und vier freie Sitze')

  browser = await starten()
  const zweiteGruppe = await Promise.all(konten.map((person) => anmelden(browser, person)))
  for (const person of zweiteGruppe) await beitreten(person)
  const gast = zweiteGruppe[1].seite
  await klick(gast, 'Tischchat')
  const chat = gast.getByRole('region', { name: 'Tischkommunikation' })
  await chat.getByRole('textbox', { name: 'Nachricht', exact: true }).fill('Wieder am Tisch!')
  await klick(gast, 'Senden')
  await chat.getByText('Wieder am Tisch!', { exact: true }).waitFor()
  await klick(gast, 'Daumen hoch')
  await gast.locator('.spieler h3 .tisch-smiley').waitFor()
  console.log('PASS Chat und Smileys nach Abschluss und neuem Beitritt wieder verfügbar')

  const zweiteHand = await ziehen(zweiteGruppe[0].seite)
  const geber = zweiteGruppe.find((person) => person.id === zweiteHand.kartengeber_id)
  await verteilenRennen(geber, zweiteHand)
  assert.deepEqual(guthaben(konten), [90, 90, 90, 90])
  assert.equal(stand().spielstatus.topf, 20)
  assert.equal(gebuehr(ersteHand.spielstatus.handId), '1:20')
  const fehlversuche = sql("select count(*) from cron.job_run_details d join cron.job j using(jobid) where j.jobname='charwali-fristen' and d.status='failed'")
  assert.equal(fehlversuche,'0')
  console.log('PASS zwei gleichzeitige manuelle Anfragen und Server-Worker: eine Verteilung, eine Einsatzbuchung, keine doppelte Gebühr')
} finally {
  await browser?.close()
}
