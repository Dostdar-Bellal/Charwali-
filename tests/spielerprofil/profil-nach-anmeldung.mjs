import assert from 'node:assert/strict'
import { chromium } from 'playwright-core'

// Local Vite build with a dummy Supabase URL/key. All API requests are mocked.
const app = process.env.CHARWALI_LOCAL_APP || 'http://127.0.0.1:4184'
const api = 'http://127.0.0.1:54321'
const browser = await chromium.launch({ executablePath: process.env.CHARWALI_TEST_CHROMIUM || '/usr/bin/chromium', args:['--no-sandbox'] })
const id = '00000000-0000-4000-8000-000000000003'
const user = { id, aud:'authenticated', email:'spieler@example.com', user_metadata:{spieler_name:'Testperson'} }
const token = [{alg:'HS256',typ:'JWT'}, {exp:Math.floor(Date.now()/1000)+3600,sub:id}]
  .map(val=>Buffer.from(JSON.stringify(val)).toString('base64url')).join('.')+'.bG9rYWw'
try {
  for (const width of [1440,390]) {
    const p = await browser.newPage({viewport:{width,height:820},isMobile:width<500,hasTouch:width<500,serviceWorkers:'block'})
    p.setDefaultTimeout(10000)
    const errors = []
    p.on('pageerror', e=>errors.push(e.message))
    let profil = {spieler_name:'Testperson',land_code:null,profilfoto:null}
    let profilSchreibzugriffe = 0
    let fotoSchreibzugriffe = 0
    await p.route('**/*', route=>{
      const req=route.request()
      const url=new URL(req.url())
      if(url.origin===app) return route.continue()
      if(url.origin!==api) return route.abort()
      const reply=(json,status=200)=>route.fulfill({json,status})
      switch(url.pathname.split('/').pop()) {
        case 'token':return reply({user,access_token:token,refresh_token:'mock',expires_in:3600,token_type:'bearer'})
        case 'user':return reply(user)
        case 'logout':return route.fulfill({status:204})
        case 'charwali_konto_status':return reply({spieler_name:profil.spieler_name,deaktiviert:false,bestaetigung_erforderlich:false,bedingungen_version:'2026-12-13-v2'})
        case 'charwali_profile':return reply([profil])
        case 'spielstaende':return reply([{spielstand:{token:200}}])
        case 'charwali_ist_administrator':return reply(false)
        case 'charwali_training':return reply({rest:10})
        case 'charwali_lobby_tische':return reply([])
        case 'charwali_profil_speichern': {
          assert.equal(req.headers().authorization,'Bearer '+token)
          const data=req.postDataJSON()
          profilSchreibzugriffe++
          if(data.p_spieler_name==='Vergeben') return reply({code:'23505',message:'Testduplikat'},409)
          profil={...profil,spieler_name:data.p_spieler_name,land_code:data.p_land_code}
          return reply({spieler_name:profil.spieler_name,land_code:profil.land_code})
        }
        case 'charwali_profilfoto_speichern': {
          assert.equal(req.headers().authorization,'Bearer '+token)
          const {p_foto}=req.postDataJSON()
          assert.match(p_foto,/^data:image\/jpeg;base64,/)
          assert.ok(p_foto.length<=100000)
          profil={...profil,profilfoto:p_foto}
          fotoSchreibzugriffe++
          return route.fulfill({status:204})
        }
        default:return reply([])
      }
    })
    const button=name=>p.getByRole('button',{name,exact:true})
    async function login(name) {
      await button('Anmelden').waitFor()
      assert.equal(await button('Profil bearbeiten').count(),0)
      assert.equal(await button('Profilbild ändern').count(),0)
      const nameField=p.getByPlaceholder('Spielername',{exact:true})
      if(await nameField.isVisible()) await nameField.fill(name)
      const email=p.getByPlaceholder('E-Mail',{exact:true})
      if(await email.isVisible()) await email.fill(user.email)
      await p.getByPlaceholder('Passwort',{exact:true}).fill('test-passwort')
      await button('Anmelden').click()
      await button('Profil bearbeiten').waitFor()
    }
    await p.goto(app)
    await login('Testperson')
    const form=p.getByRole('form',{name:'Profil bearbeiten'})
    await button('Profil bearbeiten').click()
    await form.getByLabel('Spielername').fill('Vergeben')
    await form.getByLabel('Land und Flagge').selectOption('DE')
    assert.ok(await form.locator('.spielerland img').isVisible())
    await form.getByRole('button',{name:'Speichern',exact:true}).click()
    await form.getByRole('alert').getByText(/bereits vergeben/).waitFor()
    assert.equal(profil.spieler_name,'Testperson')
    assert.ok(await button('Weiter zur Lobby').isDisabled())
    await form.getByLabel('Spielername').fill('Neuer Name')
    await form.getByRole('button',{name:'Speichern',exact:true}).click()
    await form.waitFor({state:'hidden'})
    assert.equal(profil.spieler_name,'Neuer Name')
    assert.equal(profil.land_code,'DE')
    assert.equal(profilSchreibzugriffe,2)
    await p.locator('.anmeldung .spielerland img').waitFor()
    assert.ok(await p.locator('.anmeldung').evaluate(el=>el.scrollWidth<=el.clientWidth))
    await button('Profilbild ändern').click()
    const dialog=p.getByRole('dialog',{name:'Profilbild wählen'})
    await dialog.getByRole('button',{name:'Cartoons',exact:true}).click()
    await dialog.getByRole('button',{name:'Panda',exact:true}).click()
    await dialog.getByRole('button',{name:'Speichern',exact:true}).click()
    await dialog.waitFor({state:'hidden'})
    assert.equal(fotoSchreibzugriffe,1)
    await button('Weiter zur Lobby').click()
    const portrait=p.locator('.portrait')
    await portrait.waitFor()
    assert.equal(await portrait.locator('.profil-bild').getAttribute('src'),profil.profilfoto)
    assert.equal(await button('Profil bearbeiten').count(),0)
    assert.equal(await button('Profilbild ändern').count(),0)
    await button('Abmelden').click()
    await login('Neuer Name')
    await p.getByText('Neuer Name',{exact:true}).waitFor()
    assert.equal(await p.locator('.anmeldung > img.profil-bild').getAttribute('src'),profil.profilfoto)
    await p.locator('.anmeldung .spielerland img').waitFor()
    assert.equal(profilSchreibzugriffe,2)
    assert.equal(fotoSchreibzugriffe,1)
    assert.deepEqual(errors,[])
    console.log(width+'px: Profil, Land, Flagge, Namenskonflikt, Foto und erneute Anmeldung OK')
    await p.close()
  }
} finally { await browser.close() }
