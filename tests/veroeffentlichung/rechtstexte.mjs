import assert from 'node:assert/strict'
import { chromium } from 'playwright-core'
import { nutzungsbedingungenVersion } from '../../src/rechtstexte.js'

const app = new URL(process.env.CHARWALI_TEST_APP ?? 'http://127.0.0.1:4173')
const api = new URL(process.env.CHARWALI_TEST_API ?? 'http://127.0.0.1:54321')
for (const url of [app, api]) assert.equal(url.hostname, '127.0.0.1')
const browser = await chromium.launch({ executablePath: process.env.CHARWALI_TEST_CHROMIUM ?? '/usr/bin/chromium' })
const seiten = [
  ['impressum', 'Impressum', 'Legal notice'],
  ['datenschutz', 'Datenschutzerklärung', 'Privacy policy'],
  ['nutzungsbedingungen', 'Nutzungsbedingungen', 'Terms of use'],
]
const quer = (seite, lang) => new URL(`/?recht=${seite}&lang=${lang}`, app).href
try {
  for (const width of [320, 810, 1440]) {
    const kontext = await browser.newContext({ viewport: { width, height: 900 }, serviceWorkers: 'block' })
    const page = await kontext.newPage()
    const registrierungen = []
    const anfragen = []
    await page.route(api.origin + '/**', (route) => {
      const anfrage = route.request()
      const pfad = new URL(anfrage.url()).pathname
      const headers = {
        'access-control-allow-origin': app.origin,
        'access-control-allow-methods': 'GET, POST, OPTIONS',
        'access-control-allow-headers': anfrage.headers()['access-control-request-headers'] ?? '*',
      }
      if (anfrage.method() === 'OPTIONS') return route.fulfill({ status: 204, headers })
      anfragen.push(pfad)
      if (pfad === '/auth/v1/signup') {
        registrierungen.push(anfrage.postDataJSON())
        return route.fulfill({ json: { user: { id: '00000000-0000-4000-8000-000000000001' } }, headers })
      }
      return route.fulfill({ status: 404, headers })
    })
    await page.goto(app.href)
    const navigation = page.getByRole('navigation', { name: 'Rechtliche Informationen zur Anmeldung' })
    for (const [seite, deutsch, englisch] of seiten) {
      assert.equal(await navigation.getByRole('link', { name: deutsch, exact: true }).getAttribute('href'),
        new URL(quer(seite, 'de')).pathname + new URL(quer(seite, 'de')).search)
      await navigation.getByRole('link', { name: deutsch, exact: true }).click()
      await page.getByRole('heading', { name: deutsch, exact: true }).waitFor()
      await page.getByText('Version ' + nutzungsbedingungenVersion).waitFor()
      assert.equal(await page.locator('html').getAttribute('lang'), 'de')
      assert.equal(await page.getByRole('button', { name: 'Anmelden', exact: true }).count(), 0)
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1))
      await page.getByRole('link', { name: 'English', exact: true }).click()
      await page.getByRole('heading', { name: englisch, exact: true }).waitFor()
      assert.equal(page.url(), quer(seite, 'en'))
      assert.equal(await page.locator('html').getAttribute('lang'), 'en')
      await page.getByText('Version ' + nutzungsbedingungenVersion).waitFor()
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1))
      if (seite === 'impressum') {
        if (process.env.CHARWALI_TEST_BETREIBER_NICHT_KONFIGURIERT) {
          await page.getByText('Operator name, address and email are pending release configuration.').waitFor()
          assert.equal(await page.locator('address').count(), 0)
        } else {
          await page.locator('address').getByText('Fiktiver Betreiber').waitFor()
          assert.equal(await page.locator('address a').getAttribute('href'), 'mailto:test@example.invalid')
        }
      }
      await page.getByRole('link', { name: 'Back to CHARWALI' }).click()
    }

    assert.deepEqual(anfragen, [])
    await page.getByRole('button', { name: 'Konto erstellen', exact: true }).click()
    await page.getByPlaceholder('Spielername').fill('Rechtstest')
    await page.getByPlaceholder('E-Mail').fill('rechtstest@example.invalid')
    await page.getByPlaceholder('Passwort').fill('Testpasswort')
    const registrieren = page.getByRole('button', { name: 'Registrieren', exact: true })
    const bestaetigen = page.getByRole('checkbox', { name: /Ich akzeptiere die Nutzungsbedingungen/ })
    assert.ok(await registrieren.isDisabled())
    assert.equal(await page.getByRole('button', { name: 'Zur Anmeldung', exact: true }).isEnabled(), true)
    assert.equal(registrierungen.length, 0)
    await page.getByRole('checkbox', { name: /mindestens 18/ }).check()
    await bestaetigen.check()
    assert.ok(await registrieren.isEnabled())
    await bestaetigen.uncheck()
    assert.ok(await registrieren.isDisabled())
    await bestaetigen.check()
    await registrieren.click()
    await page.getByText('Registrierung erfolgreich.').waitFor()
    assert.equal(registrierungen.length, 1)
    assert.equal(registrierungen[0].data.nutzungsbedingungen_version, nutzungsbedingungenVersion)
    assert.ok(await registrieren.isDisabled())
    await kontext.close()
    console.log(`PASS Rechtstexte DE/EN ohne Anmeldung, Betreiberkonfiguration und Bestätigung bei ${width} px`)
  }
} finally {
  await browser.close()
}
