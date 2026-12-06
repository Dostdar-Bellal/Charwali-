import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile, readdir } from 'node:fs/promises'
import { createRequire } from 'node:module'

const { Client } = createRequire(import.meta.url)('pg')
const server = new URL(process.env.CHARWALI_TEST_PG)
assert.equal(server.hostname, '127.0.0.1')
assert.ok(server.port, 'Port der isolierten PostgreSQL-Instanz angeben.')
const datenbank = 'charwali_reserve_' + randomUUID().replaceAll('-', '')
const datenbankUrl = new URL(server)
datenbankUrl.pathname = '/' + datenbank
const connect = async (url = datenbankUrl) => {
  const verbindung = new Client({ connectionString: url.href, statement_timeout: 15000 })
  await verbindung.connect()
  return verbindung
}
const laufendesSpiel = process.argv.includes('--laufendes-spiel')
const admin = await connect(server)
let db
testlauf: try {
  await admin.query(`create database ${datenbank}`)
  db = await connect()
  const sql = async (abfrage, argumente) => (await db.query(abfrage, argumente)).rows
  const ausDatei = async (pfad) => db.query((await readFile(new URL('../../' + pfad, import.meta.url), 'utf8'))
    .replace(/^\\set ON_ERROR_STOP on\r?\n/m, ''))
  await sql(`
    do $$ begin
      if not exists (select from pg_roles where rolname='anon') then create role anon; end if;
      if not exists (select from pg_roles where rolname='authenticated') then create role authenticated; end if;
      if not exists (select from pg_roles where rolname='service_role') then create role service_role; end if;
    end $$;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    grant usage on schema auth to authenticated, anon;
  `)
  await ausDatei('tests/gebuehren/basisschema.sql')

  const migrationen = (await readdir(new URL('../../supabase/migrations/', import.meta.url))).sort()
  const reserveMigration = migrationen.find((datei) => datei.includes('tischreserve'))
  for (const datei of migrationen) {
    if (datei === reserveMigration) break
    await ausDatei('supabase/migrations/' + datei)
  }

  await sql(`
    alter table charwali_tische add constraint charwali_tische_tisch_nummer_check
      check (((tisch_nummer >= 1) and (tisch_nummer <= 5)));
    insert into charwali_tische(tisch_nummer,einsatz)
      select n,e from unnest(array[5,10,20,50,100]) with ordinality as x(e,n);
    insert into charwali_sitzplaetze(tisch_id,platz_nummer)
      select id,n from charwali_tische cross join generate_series(1,4) n;
  `)
  await assert.rejects(sql('insert into charwali_tische(tisch_nummer,einsatz) values (6,5)'),
    { code: '23514', constraint: 'charwali_tische_tisch_nummer_check' })
  const konto = Array.from({ length: laufendesSpiel ? 7 : 64 }, () => randomUUID())
  await sql('insert into auth.users select unnest($1::uuid[])', [konto])
  await sql(`insert into charwali_profile(id,spieler_name)
    select id,'Testspieler '||n from unnest($1::uuid[]) with ordinality as x(id,n)`, [konto])
  if (laufendesSpiel) {
    await sql('alter table charwali_tische drop constraint charwali_tische_tisch_nummer_key')
    await sql(`update charwali_profile set spieler_name='Saida' where id=$1`, [konto[0]])
    await sql(`update spielstaende s set spielstand=jsonb_build_object('token',x.token,'altstand',true)
      from unnest($1::uuid[], array[100,100,100,100,100,145,400]) x(id,token) where s.id=x.id`, [konto])
    await sql(`update charwali_sitzplaetze s set spieler_id=$1,spieler_name='Saida',status='besetzt',bereit=true
      from charwali_tische t where s.tisch_id=t.id and t.tisch_nummer=1 and s.platz_nummer=1`, [konto[0]])
    await sql(`
      insert into charwali_spiele(tisch_id,phase,aktuelle_runde,spielstatus)
        select id,'runde',2,jsonb_build_object('handId',gen_random_uuid(),'topf',20,'revision',7)
        from charwali_tische where tisch_nummer=1
    `)
    await sql(`insert into charwali_spieler_karten(tisch_id,spieler_id,karten)
      select id,$1,'[{"id":"testkarte"}]' from charwali_tische where tisch_nummer=1`, [konto[0]])
    await sql(`
      insert into charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
        select gen_random_uuid(),1,id,$1,20*gebuehr,gebuehr
        from charwali_tische cross join generate_series(1,56) n
        cross join lateral (select case when n<=31 then 2 else 1 end as gebuehr) x where tisch_nummer=1
    `, [konto[0]])
    await sql('insert into charwali_administratoren values ($1)', [konto[0]])
    assert.deepEqual((await sql(`select
      (select count(*)::int from auth.users) as konten,
      (select count(*)::int from spielstaende) as guthaben,
      (select sum((spielstand->>'token')::int)::int from spielstaende) as token,
      (select (s.spielstand->>'token')::int from spielstaende s join charwali_profile p using(id)
        where p.spieler_name='Saida') as saida,
      (select count(*)::int from charwali_gebuehrenbuchungen) as buchungen,
      (select sum(gebuehr)::int from charwali_gebuehrenbuchungen) as gebuehren`))[0],
    { konten: 7, guthaben: 7, token: 1045, saida: 100, buchungen: 56, gebuehren: 87 })
  } else {
    await sql(`update spielstaende set spielstand='{"token":0,"altstand":true}' where id=$1`, [konto[63]])
    await sql(`insert into charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
      select gen_random_uuid(),1,id,$1,20,1 from charwali_tische where tisch_nummer=1`, [konto[63]])
  }

  const snapshot = async (...tabellen) => {
    const bestand = {}
    for (const tabelle of tabellen) {
      bestand[tabelle] = await sql(`select to_jsonb(t) as zeile from ${tabelle} t order by to_jsonb(t)`)
    }
    return bestand
  }
  const kontodaten = ['auth.users', 'charwali_profile', 'spielstaende', 'charwali_gebuehrenbuchungen']
  const spielDaten = ['charwali_spiele', 'charwali_sitzplaetze', 'charwali_spieler_karten', 'charwali_spielabschluesse']
  const bestand = await snapshot(...kontodaten, ...spielDaten)
  const alteTische = await sql('select id,tisch_nummer,einsatz,wartung from charwali_tische order by tisch_nummer')
  await ausDatei('supabase/migrations/' + reserveMigration)
  assert.deepEqual(await sql('select id,tisch_nummer,einsatz,wartung from charwali_tische where tisch_nummer<=5 order by tisch_nummer'), alteTische)
  for (const [nummer, code] of [[0, '23514'], [-1, '23514'], [null, '23502'], [1, '23505']]) {
    await assert.rejects(sql('insert into charwali_tische(tisch_nummer,einsatz) values ($1,5)', [nummer]), { code })
  }
  const [{ indizes }] = await sql(`select count(*)::int as indizes from pg_index
    where indrelid='public.charwali_tische'::regclass and indisunique and indnkeyatts=1
      and indkey[0]=(select attnum from pg_attribute where attrelid='public.charwali_tische'::regclass
        and attname='tisch_nummer')`)
  assert.equal(indizes, 1)
  const nachMigration = await snapshot(...kontodaten, ...spielDaten)
  if (laufendesSpiel) {
    const [reserve] = await sql('select id,tisch_nummer,einsatz from charwali_tische where tisch_nummer>5')
    assert.equal(reserve.tisch_nummer, 6)
    assert.equal(reserve.einsatz, 5)
    assert.equal(nachMigration.charwali_spiele.filter(({ zeile }) => zeile.tisch_id === reserve.id).length, 1)
    assert.equal(nachMigration.charwali_sitzplaetze.filter(({ zeile }) => zeile.tisch_id === reserve.id).length, 4)
    for (const tabelle of ['charwali_spiele', 'charwali_sitzplaetze']) {
      nachMigration[tabelle] = nachMigration[tabelle].filter(({ zeile }) => zeile.tisch_id !== reserve.id)
    }
    assert.deepEqual(nachMigration, bestand)
    const stufen = await sql(`select einsatz from charwali_tische where not wartung and not automatisch_inaktiv
      and charwali_tisch_vollstaendig_frei(id,clock_timestamp()) order by einsatz`)
    assert.deepEqual(stufen.map(({ einsatz }) => einsatz), [5, 10, 20, 50, 100])
    await sql(`insert into charwali_gebuehrenbuchungen(hand_id,runde,tisch_id,gewinner_id,brutto,gebuehr)
      values (gen_random_uuid(),1,$1,$2,60,3)`, [reserve.id, konto[0]])
    await sql('update charwali_tische set automatisch_inaktiv=true where id=$1', [reserve.id])
    await sql("select set_config('request.jwt.claim.sub',$1,false)", [konto[0]])
    await sql('set role authenticated')
    const [{ bericht }] = await sql('select charwali_administration() as bericht')
    assert.equal(bericht.einnahmen.gesamt, 90)
    assert.equal(bericht.buchungenAnzahl, 57)
    assert.equal(bericht.tische.find(({ nummer }) => nummer === 6).einnahmen.gesamt, 3)
    assert.ok(bericht.buchungen.some((b) => b.tisch_nummer === 6 && b.gebuehr === 3))
    console.log('PASS Altbeschränkung, Tisch 6 beim Upgrade, laufendes Spiel, 7 Konten / 1045 Token / 56 Buchungen / 87 Token; Administration für Tisch 6')
    break testlauf
  }
  assert.deepEqual(nachMigration, bestand)
  for (const test of [
    'tests/veroeffentlichung/datenbank.sql', 'tests/tischfunktionen/datenbank.sql',
    'tests/gebuehren/abrechnung.sql', 'tests/training/datenbank.sql', 'tests/aufdeckfristen/datenbank.sql',
  ]) {
    await ausDatei(test)
    console.log('PASS', test)
  }

  const frei = () => sql(`
    select einsatz, count(*)::int as anzahl from charwali_tische
    where not wartung and not automatisch_inaktiv
      and charwali_tisch_vollstaendig_frei(id,clock_timestamp())
    group by einsatz order by einsatz
  `)
  const soll = [5, 10, 20, 50, 100].map((einsatz) => ({ einsatz, anzahl: 1 }))
  assert.deepEqual(await frei(), soll)
  assert.deepEqual((await sql(`select
    has_function_privilege('authenticated','public.charwali_tischreserve_pflegen()','execute') as worker,
    has_function_privilege('authenticated','public.charwali_tisch_beitreten_vor_reserve(integer)','execute') as intern,
    has_function_privilege('anon','public.charwali_lobby_tische()','execute') as lobby`))[0],
  { worker: false, intern: false, lobby: false })

  const als = async (person, abfrage, argumente = []) => {
    const client = await connect()
    try {
      await client.query('set role authenticated')
      await client.query("select set_config('request.jwt.claim.sub',$1,false)", [person])
      return (await client.query(abfrage, argumente)).rows
    } finally {
      await client.end()
    }
  }
  const beitreten = (person, nummer) => als(person, 'select * from charwali_tisch_beitreten($1)', [nummer])
  const tische = () => sql(`select * from charwali_tische order by einsatz,gruppenplatz`)
  const besetzen = async (ziele, start) => {
    const anfang = performance.now()
    const resultate = await Promise.all(ziele.flatMap(({ tisch_nummer }, i) =>
      Array.from({ length: 4 }, (_, j) => beitreten(konto[start + i * 4 + j], tisch_nummer))))
    for (let i = 0; i < resultate.length; i += 4) {
      assert.deepEqual(resultate.slice(i, i + 4).map(([sitz]) => sitz.platz_nummer).sort(), [1, 2, 3, 4])
    }
    assert.deepEqual(await frei(), soll)
    return Math.round(performance.now() - anfang)
  }

  const dauerA = await besetzen(await tische(), 0)
  const nachA = await tische()
  assert.equal(nachA.length, 10)
  const dauerB = await besetzen(nachA.filter((t) => t.gruppenplatz === 2), 20)
  const nachB = await tische()
  assert.equal(nachB.length, 15)
  console.log(`PASS 2 × 20 parallele Beitritte (lokal ${dauerA} / ${dauerB} ms)`)

  const [c5, c10] = nachB.filter((t) => t.gruppenplatz === 3)
  const gleichzeitig = await Promise.allSettled([
    beitreten(konto[40], c5.tisch_nummer), beitreten(konto[40], c10.tisch_nummer),
  ])
  assert.equal(gleichzeitig.filter((r) => r.status === 'fulfilled').length, 1)
  assert.match(gleichzeitig.find((r) => r.status === 'rejected').reason.message, /anderen Spieltisch/)
  assert.equal((await sql('select count(*)::int as n from charwali_sitzplaetze where spieler_id=$1', [konto[40]]))[0].n, 1)

  const hostTisch = nachB.find((t) => t.einsatz === 20 && t.gruppenplatz === 3)
  await beitreten(konto[41], hostTisch.tisch_nummer)
  const [{ einladung }] = await als(konto[41],
    "select charwali_tischeinladung_erstellen($1,2)->>'code' as einladung", [hostTisch.id])

  const gruppe = nachB.filter((t) => t.einsatz === 100)
  const [basis, spiel, warteliste] = gruppe
  await sql(`update charwali_sitzplaetze set spieler_id=null,spieler_name=null,status='frei',
    bereit=false,zuletzt_aktiv=null where tisch_id=any($1::uuid[])`, [[basis.id, spiel.id]])
  await sql(`update charwali_spiele set phase='runde',spielstatus=jsonb_build_object('handId',gen_random_uuid(),'topf',400)
    where tisch_id=$1`, [spiel.id])
  await sql(`insert into charwali_ersatzwarteliste(hand_id,tisch_id,spieler_id)
    values(gen_random_uuid(),$1,$2)`, [warteliste.id, konto[42]])
  const vorPflege = await snapshot('charwali_spiele', 'charwali_sitzplaetze', 'charwali_tischeinladungen',
    'charwali_ersatzwarteliste', ...kontodaten)
  await sql("update charwali_tische set frei_seit=clock_timestamp()-interval '16 minutes'")
  await sql('select charwali_tischreserve_pflegen()')
  const nachPflege = await tische()
  assert.deepEqual(await snapshot('charwali_spiele', 'charwali_sitzplaetze', 'charwali_tischeinladungen',
    'charwali_ersatzwarteliste', ...kontodaten), vorPflege)
  for (const geschuetzt of [basis, spiel, warteliste, hostTisch]) {
    assert.equal(nachPflege.find((t) => t.id === geschuetzt.id).automatisch_inaktiv, false)
  }
  const [gast] = await als(konto[43], 'select * from charwali_tischeinladung_beitreten($1)', [einladung])
  assert.equal(gast.tisch_id, hostTisch.id)
  assert.deepEqual(await frei(), soll)
  console.log('PASS Laufendes Spiel, besetzte Tische, Einladung, Warteliste und vollständige Bestandsdaten')

  const [a50, b50, c50] = nachB.filter((t) => t.einsatz === 50)
  await sql(`update charwali_sitzplaetze set spieler_id=null,spieler_name=null,status='frei',bereit=false,zuletzt_aktiv=null
    where tisch_id=any($1::uuid[])`, [[a50.id, b50.id]])
  await sql("update charwali_tische set frei_seit=clock_timestamp()-interval '14 minutes 55 seconds' where einsatz=50")
  await sql('select charwali_tischreserve_pflegen()')
  assert.equal((await tische()).filter((t) => t.einsatz === 50 && t.automatisch_inaktiv).length, 0)
  await sql("update charwali_tische set frei_seit=clock_timestamp()-interval '15 minutes 1 second' where einsatz=50")
  const gesperrt = await connect()
  try {
    await gesperrt.query('begin')
    await gesperrt.query('select 1 from charwali_tische where id=$1 for update', [b50.id])
    await sql('select charwali_tischreserve_pflegen()')
    assert.equal((await tische()).find((t) => t.id === b50.id).automatisch_inaktiv, false)
  } finally {
    await gesperrt.end()
  }
  await sql('select charwali_tischreserve_pflegen()')
  assert.deepEqual((await tische()).filter((t) => t.automatisch_inaktiv && t.einsatz === 50)
    .map((t) => t.id), [b50.id, c50.id])
  await assert.rejects(beitreten(konto[44], b50.tisch_nummer), { code: 'P0002' })
  const lobby = async () => (await als(konto[44], 'select charwali_lobby_tische() as tische'))[0].tische
  assert.ok(!(await lobby()).some((t) => t.id === b50.id || t.id === c50.id))
  await beitreten(konto[44], a50.tisch_nummer)
  const reaktiviert = (await lobby()).find((t) => t.id === b50.id)
  assert.ok(reaktiviert.vollstaendig_frei)
  assert.equal(reaktiviert.gruppenplatz, 2)
  assert.equal(reaktiviert.tisch_nummer, b50.tisch_nummer)
  assert.deepEqual(await frei(), soll)
  // Zwei freie Tische derselben Stufe werden in verschiedenen Transaktionen besetzt.
  const pruefSitzung = await connect()
  try {
    await pruefSitzung.query('begin')
    await pruefSitzung.query('set local role authenticated')
    await pruefSitzung.query("select set_config('request.jwt.claim.sub',$1,true)", [konto[45]])
    await pruefSitzung.query('select * from charwali_tisch_beitreten($1)', [b50.tisch_nummer])
    await pruefSitzung.query('rollback')
  } finally {
    await pruefSitzung.end()
  }
  assert.equal((await sql('select count(*)::int as n from charwali_sitzplaetze where spieler_id=$1', [konto[45]]))[0].n, 0)
  assert.equal((await tische()).find((t) => t.id === c50.id).automatisch_inaktiv, true)
  await sql(`update charwali_sitzplaetze set spieler_id=null,spieler_name=null,status='frei',
    bereit=false,zuletzt_aktiv=null where tisch_id=$1`, [a50.id])
  const vorKonkurrenz = await tische()
  await Promise.all([
    beitreten(konto[45], a50.tisch_nummer),
    beitreten(konto[46], b50.tisch_nummer),
  ])
  const nachKonkurrenz = await tische()
  assert.equal(nachKonkurrenz.length, vorKonkurrenz.length)
  assert.equal(nachKonkurrenz.find((t) => t.id === c50.id).automatisch_inaktiv, false)
  assert.deepEqual(await frei(), soll)
  console.log('PASS Gleichzeitiger Beitritt an zwei freien Tischen derselben Stufe; genau eine Reserve reaktiviert')

  assert.deepEqual(await snapshot(...kontodaten), Object.fromEntries(kontodaten.map((t) => [t, bestand[t]])))
  console.log('PASS 15-Minuten-Grenze, parallele Zeilensperre, Sichtbarkeit und Reaktivierung unter derselben ID')

  // Nach den Schutzprüfungen sämtliche synthetischen Blocker für den Lebenszyklustest entfernen.
  await sql(`
    delete from charwali_tischeinladungen;
    delete from charwali_ersatzwarteliste;
    update charwali_spiele set phase='bereit',spielstatus='{"topf":0,"revision":0}';
    update charwali_sitzplaetze set spieler_id=null,spieler_name=null,status='frei',bereit=false,zuletzt_aktiv=null;
    update charwali_tische set frei_seit=clock_timestamp()-interval '16 minutes';
    select charwali_tischreserve_pflegen();
  `)
  const nachDeaktivierung = await tische()
  assert.deepEqual((await lobby()).map(({ gruppenplatz }) => gruppenplatz), [1, 1, 1, 1, 1])
  for (const [i, { einsatz }] of soll.entries()) {
    const [basisTisch, zusatz, weiterer] = nachDeaktivierung.filter((t) => t.einsatz === einsatz)
    assert.equal(basisTisch.automatisch_inaktiv, false)
    assert.equal(zusatz.automatisch_inaktiv, true)
    assert.equal(weiterer.automatisch_inaktiv, true)
    await assert.rejects(beitreten(konto[50 + i], zusatz.tisch_nummer), { code: 'P0002' })
    await beitreten(konto[50 + i], basisTisch.tisch_nummer)
    const sichtbare = (await lobby()).filter((t) => t.einsatz === einsatz)
    assert.equal(sichtbare.length, 2)
    assert.ok(sichtbare.some((t) => t.id === zusatz.id && t.gruppenplatz === zusatz.gruppenplatz &&
      t.tisch_nummer === zusatz.tisch_nummer && t.vollstaendig_frei))
    assert.ok(!sichtbare.some((t) => t.id === weiterer.id))
  }
  assert.equal((await tische()).length, nachDeaktivierung.length)
  assert.deepEqual(await frei(), soll)
  assert.deepEqual(await snapshot(...kontodaten), Object.fromEntries(kontodaten.map((t) => [t, bestand[t]])))
  console.log('PASS Deaktivierung und Reaktivierung unter derselben ID in allen fünf Einsatzstufen')

  const anzahlAktiv = (await lobby()).length
  await sql(`
    with angelegt as (
      insert into charwali_tische(tisch_nummer,einsatz,gruppenplatz,automatisch_inaktiv)
      select nextval('charwali_zusaetzliche_tischnummer'),5,10000+n,n>100
      from generate_series(1,1100) n returning id,automatisch_inaktiv
    )
    insert into charwali_sitzplaetze(tisch_id,platz_nummer,spieler_id,status)
    select id,n,
      case when n=1 and not automatisch_inaktiv then gen_random_uuid() end,
      case when n=1 and not automatisch_inaktiv then 'besetzt' else 'frei' end
    from angelegt cross join generate_series(1,4) n;
    analyze charwali_tische;
    analyze charwali_sitzplaetze;
  `)
  const lastbeginn = performance.now()
  const abfragen = await Promise.all(Array.from({ length: 20 }, lobby))
  assert.ok(abfragen.every((daten) => daten.length === anzahlAktiv + 100))
  console.log(`PASS 20 parallele Lobbyabrufe bei 100 zusätzlichen aktiven und 1000 inaktiven Tischen (lokal ${Math.round(performance.now()-lastbeginn)} ms)`)
} finally {
  await db?.end()
  await admin.query(`drop database if exists ${datenbank}`)
  await admin.end()
}
