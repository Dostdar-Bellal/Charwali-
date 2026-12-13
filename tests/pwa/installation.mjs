import { chromium, devices } from 'playwright-core'
import assert from 'node:assert/strict'

// Fresh temporary Chromium profiles only. Serve a dummy-configured build on loopback.
const root = 'http://127.0.0.1:4187/'
for (const [device, instruction] of [['Desktop Chrome','Adressleiste'],['Pixel 5','Startbildschirm'],['iPhone 13','Safari']]) {
  const {defaultBrowserType, ...options} = devices[device]
  const context = await chromium.launchPersistentContext('', {
    ...options, locale:'de-DE', executablePath:process.env.CHARWALI_TEST_CHROMIUM || '/usr/bin/chromium',
  })
  try {
    context.setDefaultTimeout(6000)
    const page = context.pages()[0]
    const button = page.locator('.pwa-installation button')
    await page.goto(root)
    await page.evaluate(() => navigator.serviceWorker.ready.then(r => r.scope))
    await page.waitForFunction(() => !!navigator.serviceWorker.controller)
    assert.equal(await button.innerText(),'CHARWALI installieren')
    const session = await context.newCDPSession(page)
    assert.deepEqual((await session.send('Page.getAppManifest')).errors,[])
    assert.deepEqual((await session.send('Page.getInstallabilityErrors')).installabilityErrors,[])
    await page.evaluate(() => { window.charwaliInstallPrompt = null })
    await page.reload()
    await page.evaluate(() => { window.charwaliInstallPrompt = null; window.dispatchEvent(new Event('pageshow')) })
    await button.click()
    assert.ok((await page.locator('.pwa-installation').innerText()).includes(instruction))
    const offer = () => page.evaluate(() => {
      const event = new Event('beforeinstallprompt',{cancelable:true})
      event.prompt = async () => {
        window.calls = (window.calls || 0)+1
        return {outcome:'dismissed'}
      }
      window.dispatchEvent(event)
      return event.defaultPrevented
    })
    assert.ok(await offer())
    await button.click()
    assert.equal(await page.evaluate(()=>window.calls),1)
    if (device === 'iPhone 13') {
      await page.addInitScript(()=>Object.defineProperty(navigator,'standalone',{value:true}))
      await page.reload()
      await page.locator('.anmeldung').waitFor()
      assert.equal(await button.count(),0)
    } else {
      await session.send('PWA.install',{manifestId:root, installUrlOrBundleUrl:root})
      await session.send('PWA.changeAppUserSettings',{manifestId:root, displayMode:'standalone'})
      const launched = context.waitForEvent('page')
      await session.send('PWA.launch',{manifestId:root})
      const app = await launched
      await app.locator('.anmeldung').waitFor()
      assert.equal(app.url(),root)
      assert.ok(await app.evaluate(()=>matchMedia('(display-mode: standalone)').matches))
      assert.equal(await app.locator('.pwa-installation').count(),0)
      await button.waitFor({state:'hidden'})
      await page.reload()
      await page.locator('.anmeldung').waitFor()
      assert.equal(await button.count(),0)
      await session.send('PWA.uninstall',{manifestId:root})
      await offer()
      await button.waitFor()
    }
    console.log(device,'OK')
  } finally { await context.close() }
}
