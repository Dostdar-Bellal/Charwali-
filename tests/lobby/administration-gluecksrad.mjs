import assert from 'node:assert/strict'
import { execFile, execFileSync } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { promisify } from 'node:util'
import { chromium } from 'playwright-core'

const api = new URL(process.env.CHARWALI_TEST_API)
const app = new URL(process.env.CHARWALI_TEST_APP)
for (const url of [api, app]) assert.equal(url.hostname, '127.0.0.1')
const db = process.env.CHARWALI_TEST_DB_CONTAINER
const serviceKey = process.env.CHARWALI_TEST_SERVICE_KEY
const publicKey = process.env.VITE_SUPABASE_PUBLISHABLE_KEY
assert.ok(db && serviceKey && publicKey)

const sqlArgs = (query) => ['exec', db, 'psql', '-X', '-U', 'postgres', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query]
const sql = (query) => execFileSync('docker', sqlArgs(query), { encoding: 'utf8' }).trim()
const sqlParallel = (query) => promisify(execFile)('docker', sqlArgs(query))
const anfrage = (pfad, body, jwt = publicKey, method = 'POST') => fetch(new URL(pfad, api), {
  method, headers: { apikey: publicKey, authorization: 'Bearer ' + jwt, 'content-type': 'application/json' },
  body: body == null ? undefined : JSON.stringify(body),
})
const rpc = (name, body, jwt) => anfrage('/rest/v1/rpc/charwali_' + name, body, jwt)
async function antwort(response) {
  const data = await response.json()
  assert.ok(response.ok, JSON.stringify(data))
  return data
}

async function konto(metadata = {}) {
  const email = randomUUID() + '@example.com'
  const password = randomUUID()
  const { id } = await antwort(await anfrage('/auth/v1/admin/users', {
    email, password, email_confirm: true, user_metadata: metadata,
  }, serviceKey))
  assert.match(id, /^[0-9a-f-]{36}$/)
  const name = `Lokal ${id}`
  sql(`insert into public.charwali_profile(id,spieler_name) values ('${id}','${name}');
    insert into public.spielstaende values ('${id}','{"token":200,"bestehend":true}',now())`)
  const auth = await antwort(await anfrage('/auth/v1/token?grant_type=password', { email, password }))
  return { id, name, email, password, jwt: auth.access_token }
}

const preise = [5, 10, 20, 50, 100, 200].map((token, index) => ({
  token, wahrscheinlichkeit: [30, 30, 20, 15, 4, 1][index],
}))
const admin = await konto()
const spieler = await konto({ role: 'admin', is_admin: true })
const browserSpieler = await konto()
sql(`insert into public.charwali_administratoren values ('${admin.id}')`)

assert.equal(await antwort(await rpc('ist_administrator', {}, admin.jwt)), true)
assert.equal(await antwort(await rpc('ist_administrator', {}, spieler.jwt)), false)
assert.equal((await rpc('administration', {}, spieler.jwt)).status, 403)
assert.equal((await rpc('administration', {})).status, 401)
assert.equal((await rpc('gluecksrad_drehen', { p_anfrage_id: randomUUID() })).status, 401)
assert.equal((await rpc('gluecksrad_status', {})).status, 401)
for (const tabelle of ['administratoren', 'gebuehrenbuchungen', 'spielabschluesse', 'gluecksrad_gewinne']) {
  for (const { jwt } of [admin, spieler]) {
    const direkt = '/rest/v1/charwali_' + tabelle
    assert.equal((await anfrage(direkt, null, jwt, 'GET')).status, 403)
    assert.equal((await anfrage(direkt, {}, jwt)).status, 403)
  }
}
assert.equal((await anfrage('/rest/v1/spielstaende?id=eq.' + spieler.id, {
  spielstand: { token: 9999 },
}, admin.jwt, 'PATCH')).status, 403)
assert.equal((await rpc('gluecksrad_drehen', {
  p_anfrage_id: randomUUID(), p_werbevideo_bestaetigt: true,
}, spieler.jwt)).status, 404)

const vorher = await antwort(await rpc('gluecksrad_status', {}, spieler.jwt))
assert.deepEqual(vorher.preise, preise)
assert.equal(vorher.werbedrehAktiv, false)
assert.equal(vorher.naechsterDreh, null)

const berichtVorher = await antwort(await rpc('administration', {}, admin.jwt))
assert.deepEqual(berichtVorher.tische.map(({ nummer }) => nummer), [1, 2, 3, 4, 5])
assert.equal(berichtVorher.spiele, Number(sql('select count(*) from charwali_spielabschluesse')))
assert.equal(berichtVorher.einnahmen.gesamt, Number(sql('select coalesce(sum(gebuehr),0) from charwali_gebuehrenbuchungen')))

const ids = Array.from({ length: 10 }, () => randomUUID())
const drehungen = await Promise.all(ids.map(async (id) =>
  antwort(await rpc('gluecksrad_drehen', { p_anfrage_id: id }, spieler.jwt))))
const index = drehungen.findIndex(({ gewinn }) => gewinn != null)
assert.ok(index >= 0)
const erster = drehungen[index]
assert.equal(drehungen.filter(({ gewinn }) => gewinn != null).length, 1)
assert.ok(preise.some(({ token }) => token === erster.gewinn))
assert.equal(Date.parse(erster.naechsterDreh) - Date.parse(erster.serverzeit), 43_200_000)
assert.ok(drehungen.every(({ naechsterDreh }) => naechsterDreh === erster.naechsterDreh))

const bestand = () => JSON.parse(sql(`select spielstand from spielstaende where id='${spieler.id}'`))
const buchungen = () => Number(sql(`select count(*) from charwali_gluecksrad_gewinne where spieler_id='${spieler.id}'`))
assert.equal(buchungen(), 1)
assert.deepEqual(bestand(), { token: 200 + erster.gewinn, bestehend: true })
assert.equal((await antwort(await rpc('gluecksrad_drehen', {
  p_anfrage_id: ids[index],
}, spieler.jwt))).gewinn, erster.gewinn)

sql(`update charwali_gluecksrad_gewinne set gebucht_am=clock_timestamp()-interval '25 hours'
  where spieler_id='${spieler.id}'`)
assert.equal((await antwort(await rpc('gluecksrad_drehen', {
  p_anfrage_id: ids[index],
}, spieler.jwt))).gewinn, erster.gewinn)
assert.equal(buchungen(), 1)

// Eine reguläre Spielauszahlung mit derselben Kontosperre läuft neben dem Dreh.
const auszahlung = sqlParallel(`
  begin;
  select charwali_gewinn_buchen(gen_random_uuid(),'{"topf":15}',0,'${spieler.id}',15);
  select pg_sleep(2) /* charwali_radsperre_test */;
  commit;
`)
let guthabenGesperrt = false
for (let versuch = 0; versuch < 30 && !guthabenGesperrt; versuch++) {
  guthabenGesperrt = sql(`select exists (select from pg_stat_activity
    where wait_event='PgSleep' and query like '%charwali_radsperre_test%')`) === 't'
  if (!guthabenGesperrt) await new Promise((resolve) => setTimeout(resolve, 40))
}
assert.ok(guthabenGesperrt, 'Die Spielauszahlung muss das Guthaben bereits gesperrt haben.')
const zweiteAnfrage = { p_anfrage_id: randomUUID() }
const [zweiter, wiederholung] = await Promise.all([
  rpc('gluecksrad_drehen', zweiteAnfrage, spieler.jwt).then(antwort),
  rpc('gluecksrad_drehen', zweiteAnfrage, spieler.jwt).then(antwort),
  auszahlung,
])
assert.ok(preise.some(({ token }) => token === zweiter.gewinn))
assert.equal(buchungen(), 2)
assert.equal(wiederholung.gewinn, zweiter.gewinn)
assert.deepEqual(bestand(), { token: 215 + erster.gewinn + zweiter.gewinn, bestehend: true })
assert.deepEqual(await antwort(await rpc('administration', {}, admin.jwt)), berichtVorher)
sql(`update charwali_gluecksrad_gewinne set gebucht_am=gebucht_am-interval '26 hours'
  where spieler_id='${spieler.id}';
  update spielstaende set spielstand=jsonb_set(spielstand,'{token}','9223372036854775807')
  where id='${spieler.id}'`)
const fehlbuchung = await rpc('gluecksrad_drehen', { p_anfrage_id: randomUUID() }, spieler.jwt)
assert.equal((await fehlbuchung.json()).code, '22003')
assert.equal(buchungen(), 2)
assert.equal(sql(`select spielstand->>'token' from spielstaende where id='${spieler.id}'`), '9223372036854775807')


const browser = await chromium.launch({
  executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium',
  args: ['--no-sandbox', '--disable-dev-shm-usage'],
})
const knopf = (seite, name) => seite.getByRole('button', { name, exact: true })
async function anmelden(person) {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } })
  await page.goto(app.href)
  await page.getByPlaceholder('Spielername').fill(person.name)
  await page.getByPlaceholder('E-Mail').fill(person.email)
  await page.getByPlaceholder('Passwort').fill(person.password)
  await knopf(page, 'Anmelden').click()
  await knopf(page, 'Glücksrad').waitFor()
  return page
}

try {
  const normal = await anmelden(browserSpieler)
  await normal.getByText('Dein Guthaben: 200 Token', { exact: true }).waitFor()
  assert.equal(await knopf(normal, 'Administration').count(), 0)
  await knopf(normal, 'Glücksrad').click()
  await normal.getByText('200 Token', { exact: true }).waitFor()
  await knopf(normal, 'Kostenlos drehen').click()
  await normal.waitForFunction(() => document.querySelector('.gluecksrad')?.style.transform !== 'rotate(0deg)')
  await normal.getByText(/Du hast \d+ Token gewonnen/).waitFor()
  const gewinn = Number(sql(`select token from charwali_gluecksrad_gewinne where spieler_id='${browserSpieler.id}'`))
  await normal.getByText(`Du hast ${gewinn} Token gewonnen. Der Gewinn wurde gutgeschrieben.`).waitFor()
  const winkel = await normal.locator('.gluecksrad').evaluate((rad) => Number(rad.style.transform.match(/\d+/)[0]))
  const feld = preise.findIndex(({ token }) => token === gewinn)
  assert.equal(winkel % 360, (360 - feld * 60) % 360)
  await normal.getByText(`Dein Guthaben: ${200 + gewinn} Token`, { exact: true }).waitFor()
  assert.match(await normal.getByRole('timer').textContent(), /^11:59:\d\d$/)
  assert.ok(await knopf(normal, 'Kostenlos drehen').isDisabled())
  await normal.reload()
  await knopf(normal, 'Glücksrad').click()
  await normal.getByRole('timer').waitFor()
  assert.ok(await knopf(normal, 'Kostenlos drehen').isDisabled())

  const berechtigt = await anmelden(admin)
  await knopf(berechtigt, 'Administration').click()
  await berechtigt.getByRole('heading', { name: 'Einnahmen aus der Spielgebühr von 5 %' }).waitFor()
  const zeilen = berechtigt.getByRole('region', { name: 'Einnahmen je Tisch' }).getByRole('row')
  assert.equal(await zeilen.count(), 7)
  const summenzeile = berechtigt.getByRole('row', { name: /^Alle Tische/ })
  assert.equal(await summenzeile.getByRole('cell').last().textContent(), String(berichtVorher.spiele))
} finally {
  await browser.close()
}

// Kalendergrenzen in Berliner Ortszeit, Abschlusszählung und zweite Journal-Seite.
sql(`
begin;
create temporary table buchungen_test on commit drop as
  select gen_random_uuid() hand_id, gebucht_am
  from (
    select (date_trunc(einheit,now() at time zone 'Europe/Berlin') + abstand)
      at time zone 'Europe/Berlin' gebucht_am
    from unnest(array['day','week','month','year']) einheit
    cross join unnest(array[interval '0',interval '-1 second']) abstand
  ) grenzen cross join generate_series(1,4);
insert into charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr,gebucht_am)
select b.hand_id,1,t.id,'${admin.id}',10,1,b.gebucht_am
from buchungen_test b cross join charwali_tische t where t.tisch_nummer=5;
set local request.jwt.claim.sub = '${admin.id}';
set local role authenticated;
select charwali_administration(0) is not null;
reset role;
do $$
declare
  bericht jsonb := charwali_administration(0);
  lokal timestamp := now() at time zone 'Europe/Berlin';
  erwartet jsonb;
  berliner_buchungen jsonb;
begin
  with b as (
    select gebuehr, gebucht_am at time zone 'Europe/Berlin' ortszeit
    from charwali_gebuehrenbuchungen
  )
  select jsonb_build_object(
    'heute',sum(gebuehr) filter (where ortszeit::date=lokal::date),
    'woche',sum(gebuehr) filter (where to_char(ortszeit,'IYYY-IW')=to_char(lokal,'IYYY-IW')),
    'monat',sum(gebuehr) filter (where to_char(ortszeit,'YYYY-MM')=to_char(lokal,'YYYY-MM')),
    'jahr',sum(gebuehr) filter (where extract(year from ortszeit)=extract(year from lokal)),
    'gesamt',sum(gebuehr)
  ) into erwartet from b;
  assert bericht->'einnahmen'=erwartet;
  berliner_buchungen := charwali_administration(1)->'buchungen';
  assert jsonb_array_length(bericht->'buchungen')=25;
  assert jsonb_array_length(berliner_buchungen)>0;
  assert not exists (
    select 1 from jsonb_array_elements(bericht->'buchungen') erste
    join jsonb_array_elements(berliner_buchungen) zweite
      on (erste->>'hand_id',erste->>'runde')=(zweite->>'hand_id',zweite->>'runde')
  );
end
$$;
rollback;
`)

sql(`delete from public.charwali_administratoren where spieler_id='${admin.id}'`)
assert.equal((await rpc('administration', {}, admin.jwt)).status, 403)
console.log('Administration, Glücksrad, parallele Buchungen und Lobby-Oberfläche bestanden.')
