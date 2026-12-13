import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { chromium } from 'playwright-core'

const app = 'http://127.0.0.1:4186'
const api = 'http://127.0.0.1:54321'
const browser = await chromium.launch({executablePath:process.env.CHARWALI_TEST_CHROMIUM || '/usr/bin/chromium'})
const email = 'alex@example.com'
const name = 'Alex'
const pw = 'nur-lokaler-test-8943'
const foto = 'data:image/jpeg;base64,' + (await readFile('public/avatare/09.jpg')).toString('base64')
const user = {id:'00000000-0000-4000-8000-000000000003',email,aud:'authenticated',
  last_sign_in_at:new Date().toISOString(),user_metadata:{spieler_name:name}}
const token = [{alg:'HS256',typ:'JWT'}, {exp: Math.floor(Date.now()/1000)+3600}]
  .map(val => Buffer.from(JSON.stringify(val)).toString('base64url')).join('.') + '.bG9rYWw'
try {
  for (const width of [1440,390,320]) {
    const p = await browser.newPage({viewport:{width,height:820},isMobile:width<500,serviceWorkers:'block',locale:'de-DE'})
    p.setDefaultTimeout(4500)
    const errors=[]
    p.on('pageerror', e=>errors.push(e.message))
    let registrierungen=0
    let versuche=0
    await p.route('**/*',route=>{
      const req=route.request()
      const url=new URL(req.url())
      if(url.origin===app) return route.continue()
      if(url.origin!==api) return route.abort()
      const reply=(json,status=200)=>route.fulfill({json,status})
      switch(url.pathname.split('/').pop()){
        case 'signup': {
          registrierungen++
          const body=req.postDataJSON()
          assert.equal(body.email,email)
          assert.equal(body.data.spieler_name,name)
          assert.equal(body.data.volljaehrigkeit_bestaetigt,true)
          assert.equal(body.data.nutzungsbedingungen_akzeptiert,true)
          assert.equal(body.data.nutzungsbedingungen_version,'2026-12-13-v2')
          return reply(user)
        }
        case 'token':
          versuche++
          if(versuche>1) return reply({code:'invalid_credentials',message:'invalid credentials'},400)
          return reply({user,access_token:token,refresh_token:'mock',expires_in:3600,token_type:'bearer'})
        case 'user':return reply(user)
        case 'logout':return route.fulfill({status:204})
        case 'charwali_konto_status':return reply({spieler_name:name,deaktiviert:false,bestaetigung_erforderlich:false,bedingungen_version:'2026-12-13-v2'})
        case 'charwali_profile':return reply([{spieler_name:name,profilfoto:foto}])
        case 'spielstaende':return reply({spielstand:{token:200}})
        case 'charwali_ist_administrator':return reply(false)
        case 'charwali_training':return reply({rest:10})
        default:return reply([])
      }
    })
    const button=n=>p.getByRole('button',{name:n,exact:true})
    const feld=n=>p.getByPlaceholder(n,{exact:true})
    const panel=p.locator('.anmeldung')
    const check=async(mode)=>{
      await button('Anmelden').waitFor()
      assert.equal(await button('Konto erstellen').isVisible(),mode==='neu')
      assert.equal(await button('Passwort vergessen?').isVisible(),mode!=='kurz')
      assert.equal(await button('Anderes Konto verwenden').isVisible(),mode!=='neu')
      assert.equal(await feld('Spielername').isVisible(),mode==='neu')
      assert.equal(await feld('Passwort').isVisible(),mode!=='kurz')
      assert.equal(await panel.evaluate(el=>el.scrollWidth<=el.clientWidth),true)
      const overlap=await panel.evaluate(el=>{
        const boxes=[...el.querySelectorAll('button,input')].filter(e=>e.offsetWidth&&!e.closest('.passwortfeld button')).map(e=>e.getBoundingClientRect())
        return boxes.some((a,i)=>boxes.slice(i+1).some(b=>a.left<b.right&&a.right>b.left&&a.top<b.bottom&&a.bottom>b.top))
      })
      assert.equal(overlap,false)
      await panel.screenshot({path:'/tmp/login-'+width+'-'+mode+'.png'})
    }
    await p.goto(app)
    await check('neu')
    await feld('Spielername').fill(name)
    await feld('E-Mail').fill(email)
    await feld('Passwort').fill(pw)
    if(width!==320) await panel.getByRole('checkbox').check()
    await button('Anmelden').click()
    await p.locator('.lobby-profilfoto > button:enabled').waitFor()
    await p.waitForFunction(()=>JSON.parse(localStorage.getItem('charwali-letzter-spieler'))?.foto)
    const saved=await p.evaluate(()=>JSON.parse(localStorage.getItem('charwali-letzter-spieler')))
    assert.equal(saved.email,width===320?undefined:email)
    assert.equal(saved.foto,foto)
    assert.ok(!await p.evaluate(secret=>JSON.stringify([localStorage,sessionStorage]).includes(secret),pw))
    await button('Abmelden').click()
    await feld('E-Mail').waitFor()
    if(width===320) await feld('E-Mail').fill(email)
    await button('Anderes Konto verwenden').waitFor()
    assert.equal(await feld('E-Mail').inputValue(),email)
    assert.equal(await feld('Passwort').inputValue(),'')
    await check('mail')
    await button('Passwort vergessen?').click()
    assert.equal(await p.locator('#passwort-email').inputValue(),email)
    await button('Passwort vergessen?').click()
    await feld('Passwort').fill(pw)
    assert.ok(await feld('Passwort').isVisible())
    // Simulate the browser's autofill state without storing a password.
    const cdp=await p.context().newCDPSession(p)
    await cdp.send('DOM.enable')
    await cdp.send('CSS.enable')
    const {root}=await cdp.send('DOM.getDocument')
    const {nodeId}=await cdp.send('DOM.querySelector',{nodeId:root.nodeId,selector:'[name=password]'})
    await cdp.send('CSS.forcePseudoState',{nodeId,forcedPseudoClasses:['autofill']})
    await feld('Passwort').waitFor({state:'hidden'})
    await check('kurz')
    assert.equal(await panel.locator('.profil-bild').getAttribute('src'),foto)
    await button('Anmelden').click()
    await feld('Passwort').waitFor()
    assert.equal(versuche,2)
    await button('Anderes Konto verwenden').click()
    await check('neu')
    for(const n of ['Spielername','E-Mail','Passwort']) assert.equal(await feld(n).inputValue(),'')
    await button('Konto erstellen').click()
    await button('Registrieren').waitFor()
    assert.equal(await feld('Passwort').getAttribute('autocomplete'),'new-password')
    const submit=button('Registrieren')
    const checks=panel.getByRole('checkbox')
    assert.ok(await submit.isDisabled())
    assert.equal(await panel.evaluate(el=>el.scrollWidth<=el.clientWidth),true)
    assert.ok(await panel.evaluate(el=>{
      const rows=[...el.querySelectorAll('.zugang-form > *, .konto-wechsel, .recht-links')]
        .filter(row=>row.offsetHeight).map(row=>row.getBoundingClientRect())
      return rows.every((rect,i)=>!i || rect.top>=rows[i-1].bottom)
    }))
    await panel.screenshot({path:'/tmp/register-'+width+'.png'})
    await feld('Spielername').fill(name)
    await feld('E-Mail').fill(email)
    await feld('Passwort').fill('kurz')
    await checks.first().check()
    assert.ok(await submit.isDisabled())
    await checks.last().check()
    await submit.click()
    await panel.getByText(/Das Passwort muss/).waitFor()
    assert.equal(registrierungen,0)
    await feld('Passwort').fill(pw)
    await submit.click()
    await panel.getByText('Registrierung erfolgreich.').waitFor()
    assert.equal(registrierungen,1)
    assert.equal(await feld('Passwort').inputValue(),'')
    assert.ok(await submit.isDisabled())
    await button('Zur Anmeldung').click()
    await check('neu')
    assert.deepEqual(errors,[])
    console.log(width,'OK')
    await p.close()
  }
} finally { await browser.close() }
