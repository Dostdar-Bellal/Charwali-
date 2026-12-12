import { PGlite } from '@electric-sql/pglite'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { nutzungsbedingungenVersion as version } from '../../src/rechtstexte.js'

const db = new PGlite()
const migration = name => readFileSync(new URL('../../supabase/migrations/' + name + '.sql', import.meta.url), 'utf8')
const scalar = async sql => (await db.query('select ' + sql + ' as wert')).rows[0].wert
const status = () => scalar('charwali_konto_status()')
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role; create role authenticator;
    create schema auth;
    create function auth.uid() returns uuid language sql as $$select '00000000-0000-4000-8000-000000000001'::uuid$$;
    create table auth.users(id uuid primary key, raw_user_meta_data jsonb);
    insert into auth.users values(auth.uid(),'{}');
    create table charwali_profile(id uuid primary key, spieler_name text);
    insert into charwali_profile values(auth.uid(),'Test');
    create table charwali_sitzplaetze(spieler_id uuid);
    create table charwali_ersatzwarteliste(spieler_id uuid,status text);
    create table charwali_spiele(id uuid); create table charwali_tische(id uuid);
    create table charwali_spieler_karten(id uuid); create table spielstaende(id uuid);
  `)
  await db.exec(migration('202612110001_charwali_konto_und_zustimmung'))
  await db.exec("select charwali_konto_bestaetigen('2026-12-13-v1',true,true)")
  await db.exec(migration('202612120001_charwali_bedingungen_v2'))
  assert.equal(version, '2026-12-13-v2')
  assert.equal((await status()).bedingungen_version, version)
  assert.equal((await status()).bestaetigung_erforderlich, true)
  await assert.rejects(db.exec("select charwali_konto_bestaetigen('2026-12-13-v1',true,true)"), /aktuelle Fassung/)
  await assert.rejects(db.exec(`select charwali_konto_bestaetigen('${version}',false,true)`), /18 Jahre/)
  await db.exec(`select charwali_konto_bestaetigen('${version}',true,true)`)
  assert.equal(await scalar('charwali_konto.ist_aktiv()'), true)
  await db.exec('insert into charwali_sitzplaetze values(auth.uid())')
  await assert.rejects(db.exec('select charwali_konto_deaktivieren()'), /Verlasse zuerst/)
  await db.exec("delete from charwali_sitzplaetze; insert into charwali_ersatzwarteliste values(auth.uid(),'wartet')")
  await assert.rejects(db.exec('select charwali_konto_deaktivieren()'), /Verlasse zuerst/)
  await db.exec('delete from charwali_ersatzwarteliste; select charwali_konto_deaktivieren()')
  assert.equal((await status()).wiederherstellung_moeglich, true)
  assert.equal(await scalar('charwali_konto.ist_aktiv()'), false)
  assert.equal(await scalar('charwali_konto_wiederherstellen()'), true)
  await db.exec(`select charwali_konto_deaktivieren();
    update charwali_konto.deaktivierungen set deaktiviert_am=now()-interval '31 days',
    wiederherstellbar_bis=now()-interval '1 day'`)
  assert.equal(await scalar('charwali_konto_wiederherstellen()'), false)
  assert.equal((await status()).deaktiviert, true)
  await db.exec(`insert into auth.users values(gen_random_uuid(),'{"nutzungsbedingungen_version":"${version}","volljaehrigkeit_bestaetigt":true,"nutzungsbedingungen_akzeptiert":true}')`)
  assert.equal(await scalar('(select count(*)::int from charwali_konto.registrierungsnachweise)'), 3)
  console.log('PASS v1 → v2, registration, consent, seat, queue, deactivation, recovery, expiry')
} finally { await db.close() }
