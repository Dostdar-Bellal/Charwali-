import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { PGlite } from '@electric-sql/pglite'

// Run with @electric-sql/pglite installed locally. Uses only an ephemeral test database.
const db = new PGlite()
const original = await readFile(new URL('../../supabase/migrations/202612060004_charwali_kommunikation.sql', import.meta.url),'utf8')
const repair = await readFile(new URL('../../supabase/migrations/202701010001_charwali_smiley_unicode.sql', import.meta.url),'utf8')
const sender = original.match(/create function public\.charwali_tischkommunikation_senden\([\s\S]*?\n\$\$;/)[0]
const ui = await readFile(new URL('../../src/Tischkommunikation.jsx',import.meta.url),'utf8')
const symbols = [...ui.match(/const smileys = ([\s\S]*?)\n\n/)[1].matchAll(/\['([^']+)',/g)].map(m=>m[1])
assert.equal(symbols.length,7)
const player='00000000-0000-4000-8000-000000000001'
const table='00000000-0000-4000-8000-000000000002'
try {
  await db.exec(`
    create schema auth;
    create function auth.uid() returns uuid language sql stable as
      'select nullif(current_setting(''test.player'',true),'''')::uuid';
    create table charwali_sitzplaetze (tisch_id uuid,platz_nummer int,spieler_id uuid,spieler_name text,eintrittsnummer bigint);
    create table charwali_spiele (id uuid,tisch_id uuid,phase text,spielstatus jsonb);
    create table charwali_tische (id uuid,wartung boolean,automatisch_inaktiv boolean);
    create table charwali_profile (id uuid,land_code text);
    create table charwali_tischkommunikation (tisch_id uuid,spieler_id uuid,spieler_name text,land_code text,empfang bigint[],art text,nachricht text,erstellt_am timestamptz);
    create function charwali_tisch_freigebbar(text,jsonb) returns boolean language sql as 'select $1 = ''fertig''';
    insert into charwali_tische values ('${table}',false,false);
    insert into charwali_sitzplaetze values ('${table}',1,'${player}','Testperson',1);
    insert into charwali_profile values ('${player}','DE');
    insert into charwali_spiele values ('${table}','${table}','fertig','{}');
    select set_config('test.player','${player}',false);
  `)
  // Reproduce a corrupted server-side allowlist, without changing its other logic.
  await db.exec(sender.replace(/if p_art='smiley' and nachricht not in \([^)]*\) then/, "if p_art='smiley' and nachricht not in ('garbled') then"))
  const send=(art,message)=>db.query('select public.charwali_tischkommunikation_senden($1,$2,$3)',[table,art,message])
  await assert.rejects(send('smiley',symbols[0]),/Ungültiger Smiley/)
  const properties=async()=>(await db.query("select proacl,prosecdef,proconfig from pg_proc where oid='public.charwali_tischkommunikation_senden(uuid,text,text)'::regprocedure")).rows
  const before=await properties()
  await db.exec(repair)
  assert.deepEqual(await properties(),before)
  for(const symbol of symbols) {
    await db.exec('delete from charwali_tischkommunikation')
    await send('smiley',symbol)
    assert.equal((await db.query('select nachricht from charwali_tischkommunikation')).rows[0].nachricht,symbol)
    await assert.rejects(send('smiley',symbol),/warte einen Moment/)
  }
  await assert.rejects(send('smiley','nicht erlaubt'),/Ungültiger Smiley/)
  await send('chat','Hallo!')
  await assert.rejects(send('chat','https://example.com'),/ohne Links/)
  await db.exec("update charwali_spiele set phase='verteilen'")
  await assert.rejects(send('smiley',symbols[0]),/zwischen den Händen/)
  await db.exec("update charwali_spiele set phase='fertig'; delete from charwali_sitzplaetze")
  await assert.rejects(send('smiley',symbols[0]),/brauchst einen Sitz/)
  await db.exec("select set_config('test.player','',false)")
  await assert.rejects(send('smiley',symbols[0]),e=>e.code==='42501')
  assert.deepEqual(await properties(),before)
  console.log('Alle 7 Smileys, normaler Chat, Schutzprüfungen und Funktionsrechte OK')
} finally { await db.close() }
