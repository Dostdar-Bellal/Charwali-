import { chromium } from 'playwright-core'
import assert from 'node:assert/strict'
import { nutzungsbedingungenVersion as version } from '../../src/rechtstexte.js'

const browser = await chromium.launch({ executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium' })
try {
  const page = await browser.newPage({ serviceWorkers: 'block' })
  page.setDefaultTimeout(4000)
  const status = { spieler_name: 'Lokal', bedingungen_version: version, deaktiviert: true,
    wiederherstellung_moeglich: true, wiederherstellbar_bis: '2027-01-01T00:00:00Z', bestaetigung_erforderlich: true }
  const session = { access_token: 'lokal', refresh_token: 'test', expires_at: Math.floor(Date.now()/1000)+3600,
    user: { id: '00000000-0000-4000-8000-000000000001' } }
  await page.addInitScript(s => sessionStorage.setItem('sb-127-auth-token', JSON.stringify(s)), session)
  let zustimmung
  await page.route('**/*', route => {
    const url = new URL(route.request().url())
    if (url.hostname !== '127.0.0.1') return route.abort()
    if (url.port === '4173') return route.continue()
    const rpc = url.pathname.split('/').pop()
    if (rpc === 'charwali_konto_status') return route.fulfill({ json: status })
    if (rpc === 'charwali_konto_wiederherstellen') {
      status.deaktiviert = false
      return route.fulfill({ json: true })
    }
    if (rpc === 'charwali_konto_bestaetigen') {
      zustimmung = route.request().postDataJSON()
      status.bedingungen_version = 'unbekannt'
      return route.fulfill({ status: 204 })
    }
    return route.abort()
  })
  await page.goto('http://127.0.0.1:4173')
  await page.getByText('Konto wiederherstellen', { exact: true }).click()
  const button = page.getByRole('button', { name: 'Bestätigen', exact: true })
  assert.ok(await button.isDisabled())
  await page.getByRole('checkbox').first().check()
  assert.ok(await button.isDisabled())
  await page.getByRole('checkbox').last().check()
  await button.click()
  await page.getByText(/stimmt nicht mit dem Server/).waitFor()
  assert.deepEqual(zustimmung, { p_version: version, p_volljaehrig: true, p_akzeptiert: true })
  status.deaktiviert = true
  status.wiederherstellung_moeglich = false
  await page.reload()
  await page.getByText(/Wiederherstellungsfrist ist abgelaufen/).waitFor()
  assert.equal(await page.getByText('Konto wiederherstellen', { exact: true }).count(), 0)
  console.log('PASS Konto-UI: Wiederherstellung, Zustimmung, Versionskonflikt, Fristablauf')
} finally { await browser.close() }
