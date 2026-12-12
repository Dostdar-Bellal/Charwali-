import test from 'node:test'
import assert from 'node:assert/strict'
import { passwortfehler } from '../../src/passwort.js'
import { anzeigename } from '../../src/spielerprofil.js'

test('Passwortgrenzen zählen Unicode-Zeichen und UTF-8-Bytes getrennt', () => {
  assert.match(passwortfehler('123456😀'), /8 Zeichen/)
  assert.equal(passwortfehler('1234567😀'), '')
  assert.equal(passwortfehler('ä'.repeat(36)), '')
  assert.match(passwortfehler('ä'.repeat(36) + 'a'), /72/)
})

test('Lobby zeigt keine private Adresse aus Altdaten', () => {
  assert.equal(anzeigename('  Testname  '), 'Testname')
  assert.equal(anzeigename('privat@example.invalid', 'Alias'), 'Alias')
  assert.equal(anzeigename('privat@example.invalid'), 'Spieler')
})
