import { chromium } from 'playwright-core'
import assert from 'node:assert/strict'
import { neuesDeck } from '../../src/spielregeln.js'

// Lokalen Produktionsbuild mit Dummy-API auf 127.0.0.1:54321 verwenden.
const app = process.env.CHARWALI_LOCAL_APP || 'http://127.0.0.1:4189'
const browser = await chromium.launch({executablePath:process.env.CHARWALI_TEST_CHROMIUM || '/usr/bin/chromium'})
const deck = neuesDeck()
assert.equal(new Set(deck.map(k => k.id)).size,52)
const ids = [1,2,3,4].map(n => '00000000-0000-4000-8000-00000000000'+n)
const user = {id:ids[0],email:'test@example.com',aud:'authenticated',user_metadata:{}}
const defekt = deck.map((k,i)=>({...k, symbol:i%2 ? '?' : '�', rot:!k.rot, farbe:i%3 ? k.farbe : null}))
const pack = (start,n) => Array.from({length:n},(_,i)=>defekt[(start+i)%52])
const leer = [[],[],[],[]]
async function pruefen(training,width) {
  const page = await browser.newPage({viewport:{width,height:850},isMobile:width<600,serviceWorkers:'block'})
  page.setDefaultTimeout(18000)
  const fehler=[]
  page.on('pageerror',e=>{fehler.push(e.message);console.error(e.message)})
  await page.addInitScript(user=>{
    sessionStorage.setItem('sb-127-auth-token',JSON.stringify({user, access_token:'lokal-test', refresh_token:'lokal-test',token_type:'bearer',expires_at:Math.floor(Date.now()/1000)+3600}))
    // Nur Abfragen der simulierten Zustände beschleunigen.
    for(const key of ['setTimeout','setInterval']){
      const timer=window[key].bind(window)
      window[key]=(fn,ms,...args)=>timer(fn,[2500,750,450].includes(ms)?120:ms,...args)
    }
  },user)
  const sitze=ids.map((spieler_id,i)=>({spieler_id,spieler_name:i?'Platz '+i:'Nasir60',platz_nummer:i+1,bereit:true,computer:training && i>0}))
  let spiel={phase:'gezogen',kartengeber_id:ids[1],spielstatus:{}}
  let hand=[]
  await page.route('**/*',r=>{
    const url=new URL(r.request().url())
    if(url.origin===app) return r.continue()
    if(url.origin!=='http://127.0.0.1:54321') return r.abort()
    const reply=json=>r.fulfill({json})
    switch(url.pathname.split('/').pop()){
      case 'user':return reply(user)
      case 'charwali_konto_status':return reply({spieler_name:'Nasir60',deaktiviert:false,bestaetigung_erforderlich:false,bedingungen_version:'2026-12-13-v2'})
      case 'charwali_profile':return reply([{spieler_name:'Nasir60',profilfoto:null}])
      case 'spielstaende':return reply({spielstand:{token:200}})
      case 'charwali_ist_administrator':return reply(false)
      case 'charwali_training':return reply(training?{raum:'training',rest:10,menschen:1,spiel,sitze,hand:{karten:hand,entwurf:leer},erfolg:true}:{rest:10})
      case 'charwali_lobby_tische':return reply(training?[]:[{id:'t1',gruppenplatz:1,tisch_nummer:1,einsatz:5,eigener_sitz:true,besetzt:4,reserviert:0}])
      case 'charwali_sitzplaetze':return reply(sitze)
      case 'charwali_spiele':return reply(spiel)
      case 'charwali_spieler_karten':return reply({karten:hand,sortier_entwurf:leer})
      case 'charwali_spiel_aktion':return reply({erfolg:true})
      default:return reply([])
    }
  })
  async function check(cards) {
    const expected=cards.map(k=>k.id.split('-').reverse().join(' ')).sort()
    await page.waitForFunction(expected=>{
      const all=[...document.querySelectorAll('.spielkarte.vorderseite')]
      return all.map(x=>x.getAttribute('aria-label')).sort().join()===expected.join()
    },expected)
    await page.waitForFunction(()=>[...document.querySelectorAll('.vorderseite .kartenbild')]
      .every(img=>img.complete && !img.hidden))
    const result=await page.locator('.spielkarte.vorderseite').evaluateAll(all=>all.every(card=>{
      const [rank,suit]=card.getAttribute('aria-label').split(' ')
      const img=card.querySelector('.kartenbild')
      const box=img.getBoundingClientRect()
      return img.getAttribute('src')==='/karten/'+suit+'-'+rank+'.png' &&
        img.naturalWidth===480 && img.naturalHeight===700 && box.width>=30 &&
        Math.abs(box.height-box.width*70/48)<1 && !img.draggable &&
        !/[?�]/.test(card.textContent) && card.classList.contains(['Herz','Karo'].includes(suit)?'rot':'schwarz')
    }))
    assert.ok(result)
  }
  await page.goto(app)
  for(let i=0;i<52;i+=4){
    const cards=[0,13,26,39].map(j=>defekt[j+i/4])
    spiel.spielstatus={ziehungen:ids.map((spielerId,n)=>({spielerId,karte:cards[n]}))}
    await check(cards)
    if(i===36 && training) await page.locator('.ziehkarten').screenshot({path:'/tmp/karten-'+width+'.png'})
  }
  await page.locator('.bild-am-tisch:enabled').waitFor()
  assert.equal(await page.locator('.bild-am-tisch img').getAttribute('src'),'/avatare/02.jpg')
  assert.equal(await page.locator('.spieler img[src="/avatare/08.jpg"]').count(),training?3:0)
  hand=pack(0,13)
  spiel={phase:'verteilen',kartengeber_id:ids[1],sortier_ende:new Date(Date.now()+180000).toISOString(),
    spielstatus:{handId:'a',verteilStart:new Date().toISOString()}}
  await page.waitForFunction(()=>document.querySelectorAll('.verteil-karte .rueckseite').length===52)
  await page.waitForFunction(()=>document.querySelectorAll('.verteil-karte img[src="/karten/Rueckseite.png"]:not([hidden])').length===52)
  assert.equal(await page.locator('.verteil-karte svg').count(),0)
  await check(hand)
  for(let i=0;i<4;i++){
    hand=pack(i*13,13)
    if(i) spiel.spielstatus={handId:'h'+i}
    await check(hand)
    assert.equal(await page.locator('.pack-ziel, .eigene-hand select').count(),0)
    assert.equal(await page.getByText('Nächstes freies Pack').count(),0)
    if(!i && training) await page.locator('.eigene-hand').screenshot({path:'/tmp/hand-'+width+'.png'})
    await page.locator('.ziehbare-karte').first().click()
    await page.locator('.pack-feld .vorderseite').first().waitFor()
    await check(hand)
  }
  for(let runde=0;runde<4;runde++){
    for(let i=0;i<52;i+=12){
      const cards=pack(i,12)
      spiel={phase:'runde',spielstatus:{handId:'offen',runde,aktuelleAufdeckungen:ids.map((spielerId,n)=>({spielerId,karten:cards.slice(3*n,3*n+3)}))}}
      await check(cards)
    }
  }
  assert.deepEqual(fehler,[])
  console.log(training?'Training':'Mehrspieler',width,'OK')
  await page.close()
}
try {
  await Promise.all([true,false].flatMap(t=>[1440,820,360].map(w=>pruefen(t,w))))
} finally { await browser.close() }
