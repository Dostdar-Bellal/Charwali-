import assert from 'node:assert/strict'
import { chromium } from 'playwright-core'

// Local Vite build with VITE_SUPABASE_URL=http://127.0.0.1:54321, no real accounts.
const app = process.env.CHARWALI_LOCAL_APP || 'http://127.0.0.1:4184'
const browser = await chromium.launch({ executablePath: process.env.CHARWALI_TEST_CHROMIUM || '/usr/bin/chromium' })
const user = { id: '00000000-0000-4000-8000-000000000003', aud: 'authenticated',
  email: 'spieler@example.com', user_metadata: { spieler_name: 'Testperson' } }
const token = [{alg:'HS256',typ:'JWT'}, {exp: Math.floor(Date.now()/1000)+3600}]
  .map(val => Buffer.from(JSON.stringify(val)).toString('base64url')).join('.') + '.bG9rYWw'
let foto = null
let tisch = false
let fehler = false
const zugriffe = []
const errors = []
try {
  for (const width of [1440, 360]) {
    const p = await browser.newPage({ viewport: {width, height:760}, isMobile:width<500, serviceWorkers:'block' })
    p.setDefaultTimeout(5000)
    p.on('pageerror', e => errors.push(e.message))
    await p.route('**/*', route => {
      const req = route.request()
      const url = new URL(req.url())
      if (url.origin === app) return route.continue()
      if (url.origin !== 'http://127.0.0.1:54321') return route.abort()
      const reply = (json,status=200) => route.fulfill({ json,status })
      switch (url.pathname.split('/').pop()) {
        case 'token': return reply({user, access_token:token, refresh_token:'local', expires_in:3600, token_type:'bearer'})
        case 'user': return reply(user)
        case 'charwali_konto_status': return reply({spieler_name:'Testperson',deaktiviert:false,bestaetigung_erforderlich:false,bedingungen_version:'2026-12-13-v2'})
        case 'charwali_profile':
          assert.equal(req.method(),'GET')
          return reply([{spieler_name:'Testperson', profilfoto:foto}])
        case 'spielstaende':
          assert.equal(req.method(),'GET')
          return reply({spielstand:{token:200}})
        case 'charwali_ist_administrator': return reply(false)
        case 'charwali_training': return reply({rest:10})
        case 'charwali_lobby_tische': return reply([{id:'t1',einsatz:5,gruppenplatz:1,tisch_nummer:1,eigener_sitz:tisch,besetzt:2,reserviert:0}])
        case 'charwali_sitzplaetze': return reply([1,2,3,4].map(n=>({platz_nummer:n,spieler_id:n===1?'other':n===2&&tisch?user.id:null,spieler_name:n===1?'Andere':n===2&&tisch?'Testperson':null})))
        case 'charwali_tischlaender': return reply([{spieler_id:'other',profilfoto:foto}])
        case 'charwali_profilfoto_speichern': {
          assert.equal(req.headers().authorization, 'Bearer '+token)
          const data = req.postDataJSON()
          assert.deepEqual(Object.keys(data),['p_foto'])
          if(fehler) return reply({message:'Testfehler'},400)
          foto=data.p_foto
          if(foto!==null) {
            assert.match(foto,/^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/)
            assert.ok(foto.length<=100000)
          }
          zugriffe.push(foto)
          return route.fulfill({status:204})
        }
        default: return reply([])
      }
    })
    async function login() {
      await p.goto(app)
      await p.getByPlaceholder('Spielername').fill('Testperson')
      await p.getByPlaceholder('E-Mail').fill(user.email)
      await p.getByPlaceholder('Passwort',{exact:true}).fill('test-passwort')
      await p.getByRole('button',{name:'Anmelden',exact:true}).click()
    }
    const click = name=>p.getByRole('button',{name,exact:true}).click()
    const edit = ()=>click('Profilbild ändern')
    const dlg=p.getByRole('dialog',{name:'Profilbild wählen'})
    const save=async()=>{await click('Speichern'); await dlg.waitFor({state:'hidden'})}
    const lobby=p.locator('.lobby-profilfoto > img')
    await login()
    await lobby.waitFor()
    await p.locator('.lobby-profilfoto > button:enabled').waitFor()
    assert.equal(await lobby.getAttribute('src'),foto || '/avatare/02.jpg')
    const before=zugriffe.length
    await edit()
    const bilder = new Set()
    for (const gruppe of ['Männer','Frauen','Royal & elegant','Cartoons']) {
      await click(gruppe)
      assert.equal(await dlg.locator('.bildraster button').count(),10)
      const urls=await dlg.locator('.bildraster img').evaluateAll(imgs=>Promise.all(imgs.map(async img=>{
        await img.decode()
        if (img.naturalWidth!==192 || img.naturalHeight!==192) throw Error('Bildgröße')
        return img.src
      })))
      urls.forEach(url=>bilder.add(url))
      assert.ok(await dlg.evaluate(el=>el.scrollWidth<=el.clientWidth))
    }
    assert.equal(bilder.size,40)
    assert.ok(await dlg.evaluate(el=>el.scrollWidth<=el.clientWidth))
    assert.equal(await dlg.getByRole('button',{name:'Roboter'}).count(),0)
    assert.equal(await dlg.locator('img[src="/avatare/08.jpg"]').count(),0)
    await dlg.screenshot({path:'/tmp/avatar-'+width+'.png'})
    await click('Panda')
    await click('Abbrechen')
    assert.equal(zugriffe.length,before)
    await edit()
    await dlg.locator('input').setInputFiles('public/avatare/08.jpg')
    await save()
    await p.waitForFunction(()=>document.querySelector('.lobby-profilfoto > img')?.getAttribute('src')==='/avatare/02.jpg')
    assert.ok(foto.startsWith('data:image/jpeg;'))
    await edit()
    await click('Cartoons')
    await click('Fuchs')
    await save()
    assert.equal(await lobby.getAttribute('src'),foto)
    const fuchs=foto
    await edit()
    await dlg.locator('input').setInputFiles({name:'invalid.png',mimeType:'image/png',buffer:Buffer.from('bad')})
    await dlg.getByRole('alert').waitFor()
    assert.ok(await dlg.getByRole('button',{name:'Speichern'}).isDisabled())
    await dlg.locator('input').setInputFiles('public/logo-180.png')
    fehler=true
    await click('Speichern')
    await dlg.getByText(/Testfehler/).waitFor()
    assert.equal(foto,fuchs)
    fehler=false
    await save()
    assert.notEqual(foto,fuchs)
    await p.locator('.lobby-tischzeile button').first().click()
    await p.locator('.online-sitzplatz img').first().waitFor()
    assert.equal(await p.locator('.online-sitzplatz img').first().getAttribute('src'),foto)
    tisch=true
    await p.reload()
    const sitz=p.locator('.bild-am-tisch img')
    await sitz.waitFor()
    await p.locator('.bild-am-tisch:enabled').waitFor()
    assert.equal(await sitz.getAttribute('src'),foto)
    await edit()
    await click('Cartoons')
    await click('Eule')
    await save()
    assert.equal(await sitz.getAttribute('src'),foto)
    assert.notEqual(foto,fuchs)
    if (width===360) {
      await edit()
      await click('Profilfoto entfernen')
      await save()
      assert.equal(foto,null)
      assert.equal(await sitz.getAttribute('src'),'/avatare/02.jpg')
    }
    tisch=false
    await p.close()
    console.log(width,'OK')
  }
  assert.deepEqual(errors,[])
} finally {
  await browser.close()
}
