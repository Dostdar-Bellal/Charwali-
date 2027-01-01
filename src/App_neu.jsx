import OnlineAnzeige from './OnlineAnzeige.jsx'
import {Icon,en} from './LobbyUI.jsx'
import './kompakt.css'
import Spielabbruch from './Spielabbruch.jsx'
import { kartenfarbe } from './kartenfarbe.js'
import { Kartenzeichen } from './Kartenzeichen.jsx'
import { letztenSpielerLesen, useAnmeldehilfe, useProfilhinweis } from './Anmeldehilfe.js'
import { Bildauswahl, Profilbild } from './Profilbild.jsx'
import KontoZugang from './KontoZugang.jsx'
import { Passwortfeld } from './Passwortfeld.jsx'
import { mindestlaenge, passwortfehler } from './passwort.js'
import { useEffect, useRef, useState } from 'react'
import './App.css'
import kartentonUrl from './assets/spielkarte.mp3'
import Installation from './Installation.jsx'
import { PasswortVergessen } from './PasswortWiederherstellung.jsx'
import { KontoKontakt, RechtLinks } from './Rechtstexte.jsx'
import { nutzungsbedingungenVersion, rechtslink } from './rechtstexte.js'
import LobbyExtras from './LobbyExtras.jsx'
import Tischkommunikation from './Tischkommunikation.jsx'
import useTischkommunikation from './useTischkommunikation.js'
import LobbyMusik from './LobbyMusik.jsx'
import { Aufdeckausschlag, Verwarnungen } from './Aufdeckanzeige.jsx'
import Landesflagge from './Landesflagge.jsx'
import TrainingAuswahl, { Trainingslimit } from './TrainingAuswahl.jsx'
import useTraining from './useTraining.js'
import Tischeinladung, { EinladungEingeben, einladungParameter } from './Tischeinladung.jsx'
import { anzeigename, laender, nameVergeben, nameVorbereiten, namensfehler } from './spielerprofil.js'
import { anmeldePruefClient, supabase } from './supabaseClient.js'
import { istVierling, sortiereHand, vergleichePacks, werte } from './spielregeln.js'

const wartungsmeldung = 'Vorübergehend nicht verfügbar – Wartungsarbeiten'
const tischEinsaetze = [5, 10, 20, 50, 100]
function tischKennung(einsatz, platz, nummer) {
  if (!platz) return String(nummer)

  let buchstaben = ''
  for (let rest = platz; rest > 0; rest = Math.floor((rest - 1) / 26)) {
    buchstaben = String.fromCharCode(65 + (rest - 1) % 26) + buchstaben
  }
  return `${tischEinsaetze.indexOf(einsatz) + 1}-${buchstaben}`
}

function tischAuswahl(tisch) {
  return {
    id: tisch.id,
    nummer: tisch.tisch_nummer,
    einsatz: tisch.einsatz,
    kennung: tischKennung(tisch.einsatz, tisch.gruppenplatz, tisch.tisch_nummer),
  }
}

const sitzNamen = ['Rechter Spieler', 'Mittlerer Spieler', 'Linker Spieler', 'Du']
const leerePacks = () => [[], [], [], []]
const verdeckteKarten = Array.from({ length: 3 }, (_, id) => ({ id }))
const sitzSpalten = 'platz_nummer, spieler_id, spieler_name, status, bereit, eintrittsnummer, computer'
const pollIntervall = 2500
const anzeigedauerLetzteRunde = 5000
const kartenIntervall = 100
const deckGroesse = 52
const sortierdauer = 90000
const einladungscodeMuster = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const belegungsText = ['Frei', '1/4', '2/4', '3/4', 'Besetzt']
const belegungsFarbe = ['gruen', 'gruen', 'gelb', 'gelb', 'rot']

function gespeicherterTisch(benutzerId, speichern) {
  const schluessel = `charwali-tisch:${benutzerId}`
  try {
    if (speichern === null) sessionStorage.removeItem(schluessel)
    else if (speichern) sessionStorage.setItem(schluessel, speichern)
    else return sessionStorage.getItem(schluessel)
  } catch {
    // Ohne Sitzungsspeicher bleibt der manuelle Wiedereinstieg möglich.
  }
  return null
}
function Spielername({ children }) {
  return <bdi dir="auto" className="spielername">{anzeigename(children)}</bdi>
}

// Bis zum Laden und bei Netzfehlern bleiben die bisherigen Karten sichtbar.
function Kartenbild({ datei, children }) {
  const [geladen, setGeladen] = useState(false)
  return <>
    {!geladen && children}
    <img className="kartenbild" src={'/karten/' + datei + '.png'} alt=""
      draggable={false} onLoad={() => setGeladen(true)} hidden={!geladen} />
  </>
}

function Spielkarte({
  karte,
  verdeckt = false,
  onClick,
  draggable = false,
  ausgewaehlt = false,
  onDragStart,
  onDragEnd,
}) {
  if (verdeckt) {
    return (
      <div className="spielkarte rueckseite" aria-label="Verdeckte Karte">
        <Kartenbild datei="Rueckseite">
          <div className="kartenmuster">
            <span>✦</span>
            <span>✦</span>
            <span>✦</span>
          </div>
        </Kartenbild>
      </div>
    )
  }

  if (!karte) return null
  const farbe = kartenfarbe(karte)

  return (
    <button
      type="button"
      draggable={draggable}
      className={`spielkarte vorderseite ${
        farbe === 'Herz' || farbe === 'Karo' ? 'rot' : 'schwarz'
      } ${ausgewaehlt ? 'karte-ausgewaehlt' : ''} ${
        draggable ? 'ziehbare-karte' : ''
      }`}
      aria-label={`${karte.name} ${farbe ?? 'unbekannte Farbe'}`}
      onClick={onClick}
      onDragStart={onDragStart}
      onDragEnd={onDragEnd}
    >
      <Kartenbild key={karte.id} datei={farbe + '-' + karte.name}>
        <div className="karten-ecke oben-links">
          <strong>{karte.name}</strong>
          <span><Kartenzeichen farbe={farbe} /></span>
        </div>

        <div className="kartenzeichen"><Kartenzeichen farbe={farbe} /></div>

        <div className="karten-ecke unten-rechts">
          <strong>{karte.name}</strong>
          <span><Kartenzeichen farbe={farbe} /></span>
        </div>
      </Kartenbild>
    </button>
  )
}

function Spielpack({ karten = [], verdeckt = false, gewonnen = false }) {
  return (
    <div className={`karten ${gewonnen ? 'gewinner-pack' : ''} ${
  !verdeckt &&
  karten.length === 4 &&
  karten.every((karte) => karte.rang === karten[0].rang)
    ? 'vierling-leuchtet'
    : ''
}`}>
      {karten.map((karte) => (
        <Spielkarte
          key={karte.id}
          karte={karte}
          verdeckt={verdeckt}
        />
      ))}
    </div>
  )
}

function profilSpaltenLaden(client, benutzerId, spalten) {
  return client.from('charwali_profile').select(spalten).eq('id', benutzerId).maybeSingle()
}

async function spielerprofilLaden(benutzerId) {
  const profil = await profilSpaltenLaden(supabase, benutzerId, 'spieler_name, land_code, profilfoto')
  // Ältere Schemas können optionale Profilspalten noch nicht bereitstellen.
  if (['42703', 'PGRST204'].includes(profil.error?.code)) {
    return profilSpaltenLaden(supabase, benutzerId, 'spieler_name')
  }
  return profil
}

function lesefehler(datensatz, fehler, status) {
  const basis = fehler
    ? `${datensatz} konnte nicht geladen werden. Bitte wende dich an die Administration.`
    : `Für dieses Konto ist kein ${datensatz} lesbar. Bitte lass die Benutzer-ID und die Leserechte prüfen.`
  if (!import.meta.env.DEV) return basis

  // Nur bekannte Meldungen und Codes ausgeben. API-Fehler können vertrauliche Werte enthalten.
  const meldung = String(fehler?.message ?? '')
  const code = /^(?:[0-9][0-9A-Z]{4}|PGRST[0-9]{3})$/.test(fehler?.code ?? '') ? fehler.code : '—'
  let grund = 'Der Dienst hat keine freigegebene Fehlermeldung geliefert.'
  if (!fehler) grund = 'Die Abfrage lieferte keinen verwendbaren Datensatz.'
  else if (/Data API (?:is )?disabled/i.test(meldung)) grund = 'Die Supabase Data API ist deaktiviert.'
  else if (code === '42501') grund = 'Die Datenbank verweigert den Lesezugriff.'
  else if (code === '42703' || code === 'PGRST204') grund = 'Eine angeforderte Spalte fehlt im API-Schema.'
  else if (code === '42P01' || code === 'PGRST205') grund = 'Die angeforderte Tabelle fehlt im API-Schema.'
  else if (code === 'PGRST106') grund = 'Das angeforderte Schema ist über die Data API nicht verfügbar.'
  else if (status === 401) grund = 'Die Data API hat die Anmeldung oder den Projektschlüssel abgelehnt.'
  else if (status === 403) grund = 'Die Data API hat den Zugriff verweigert.'
  else if (status === 0) grund = 'Die Data API hat keine HTTP-Antwort geliefert.'
  return `${basis} Lokale Diagnose · HTTP ${status || '—'} · Code ${code} · Meldung: ${grund}`
}

export default function App() {
  const merkWunsch = useRef(null)
  const profilNachLogin = useRef(null)
  const [benutzer, setBenutzer] = useState(null)
  useEffect(() => {
    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => {
      setBenutzer(session?.user ?? null)
    })
    return () => subscription.unsubscribe()
  }, [])

  // Tischdaten und ausstehende Profilantworten gehören jeweils zu einem Konto.
  if (!benutzer) return <Charwali profilNachLogin={profilNachLogin} merkWunsch={merkWunsch} benutzer={null} />
  return <KontoZugang key={benutzer.id}>
    {(deaktivieren, wartet, fehler, aktualisieren) =>
      <Charwali profilNachLogin={profilNachLogin} merkWunsch={merkWunsch} benutzer={benutzer} konto={{ deaktivieren, wartet, fehler, aktualisieren }} />}
  </KontoZugang>
}

function Charwali({ benutzer, konto, merkWunsch, profilNachLogin }) {
  
  const [sortierteHand, setSortierteHand] = useState([])
  const [packs, setPacks] = useState(leerePacks)
  const [ablegeKarte, setAblegeKarte] = useState(null)
  const [abgelegterVierling, setAbgelegterVierling] = useState(null)
  const [sortierZeit, setSortierZeit] = useState(null)
  const [gezogeneKarteId, setGezogeneKarteId] = useState(null)
  const [meldung, setMeldung] = useState('')
  const [gewählterTisch, setGewählterTisch] = useState(null)
  const [tischId, setTischId] = useState(null)
  const [normalesSpiel, setOnlineSpiel] = useState(null)
  const [normaleSitzplaetze, setOnlineSitzplaetze] = useState([])
  const [geladeneHand, setGeladeneHand] = useState(null)
  const [verteilung, setVerteilung] = useState(null)
  const [freigegebeneRunde, setFreigegebeneRunde] = useState(null)
  const [angezeigteAbschlusshand, setAngezeigteAbschlusshand] = useState(null)
  const kartenton = useRef(null)
  const [beschaeftigt, setBeschaeftigt] = useState(false)
  const laufendeAktion = useRef(false)
  const aktualisieren = useRef(() => {})
  const [registrierungOffen, setRegistrierungOffen] = useState(false)
  const [letzterSpieler] = useState(letztenSpielerLesen)
  const [anmeldeName, setAnmeldeName] = useState(letzterSpieler?.name ?? '')
  const hilfe = useAnmeldehilfe(letzterSpieler, !benutzer && !registrierungOffen, anmeldeName)
  const [videoLaeuft, setVideoLaeuft] = useState(false)
  const [profil, setProfil] = useState(null)
  const [profilEntwurf, setProfilEntwurf] = useState(null)
  const [profilFehler, setProfilFehler] = useState('')
  const [hatSitz, setHatSitz] = useState(null)
  const [tische, setTische] = useState(null)
  const [serveruhr, setServeruhr] = useState(null)
  const [uhrzeit, setUhrzeit] = useState(() => Date.now())
  const [einladungscode, setEinladungscode] = useState(() => new URLSearchParams(location.search).get(einladungParameter))
  const [einladungsTisch, setEinladungsTisch] = useState(null)
  const [tischReserviert, setTischReserviert] = useState(0)
  const sortierEntwurfWarteschlange = useRef(Promise.resolve())
  const [guthaben, setGuthaben] = useState(null)
  const benutzerId = benutzer?.id
  const registrierterSpielername = benutzerId && profil?.id === benutzerId
    ? anzeigename(profil.spieler_name, anzeigename(benutzer.user_metadata?.spieler_name)) : null
  useProfilhinweis(registrierterSpielername, benutzer?.last_sign_in_at, benutzer?.email,
    profil?.profilfoto, merkWunsch)

  const { anfragen: trainingAnfragen, stand: trainingsstand, fehler: trainingFehler } =
    useTraining(benutzerId, Boolean(benutzerId && !gewählterTisch && !tischId && !gespeicherterTisch(benutzerId)))
  const trainingsraum = trainingsstand?.raum
  const training = Boolean(trainingsraum)
  const onlineSpiel = training ? trainingsstand.spiel : normalesSpiel
  const onlineSitzplaetze = training ? trainingsstand.sitze : normaleSitzplaetze
  const ausgewaehlterEintrag = tische?.find(({ id }) => id === gewählterTisch?.id)
  const gewaehlteKennung = gewählterTisch?.kennung ??
    (ausgewaehlterEintrag ? tischAuswahl(ausgewaehlterEintrag).kennung : gewählterTisch?.nummer)
  const tischGewählt = tischId !== null || training
  const gespeicherterSortierEntwurf = useRef(null)

  useEffect(() => {
    if (!benutzerId || tischId || training) return

    let aktiv = true
    const vorherigerTisch = gespeicherterTisch(benutzerId)
    let wiederherstellungGeprueft = Boolean(gewählterTisch)
    let laedt = false
    let erneut = false
    const laden = async () => {
      if (!aktiv) return
      if (laedt) {
        erneut = true
        return
      }
      laedt = true
      try {
        do {
          erneut = false
          const { data, error } = await supabase.rpc('charwali_lobby_tische')
          if (!aktiv) return
          if (error) {
            setMeldung('Tische konnten nicht geladen werden: ' + error.message)
            return
          }
          setTische(data)
          const sitztAmTisch = data.some((tisch) => tisch.eigener_sitz)
          setHatSitz(sitztAmTisch)
          if (sitztAmTisch) setProfilEntwurf(null)

          const zugeteilt = data.find((tisch) => tisch.vermittelt && !tisch.wartung)
          if (zugeteilt) {
            gespeicherterTisch(benutzerId, zugeteilt.id)
            setGewählterTisch(tischAuswahl(zugeteilt))
            setTischId(zugeteilt.id)
            setMeldung('Dir wurde ein freier Platz zugeteilt. Es wurde kein Einsatz abgezogen.')
            return
          }
          if (!wiederherstellungGeprueft) {
            wiederherstellungGeprueft = true
            const eigenerTisch = ({ wartung, eigener_sitz }) => !wartung && eigener_sitz
            const tisch = data.find((eintrag) => eintrag.id === vorherigerTisch && eigenerTisch(eintrag))
              ?? data.find(eigenerTisch)
            if (tisch) {
              gespeicherterTisch(benutzerId, tisch.id)
              setGewählterTisch(tischAuswahl(tisch))
              setTischId(tisch.id)
              return
            }
            gespeicherterTisch(benutzerId, null)
          }
        } while (aktiv && erneut)
      } finally {
        laedt = false
      }
    }

    const sichtbar = () => {
      if (!document.hidden) void laden()
    }
    const intervall = setInterval(sichtbar, 5000)
    document.addEventListener('visibilitychange', sichtbar)
    void laden()
    return () => {
      aktiv = false
      clearInterval(intervall)
      document.removeEventListener('visibilitychange', sichtbar)
    }
  }, [benutzerId, gewählterTisch, tischId, training])

  const ungueltigerEinladungscode = Boolean(einladungscode && !einladungscodeMuster.test(einladungscode))
  useEffect(() => {
    if (!benutzerId || !einladungscode || ungueltigerEinladungscode || tischGewählt) return
    let aktiv = true
    const laden = async () => {
      const { data, error } = await supabase.rpc('charwali_tischeinladung_anzeigen', { p_code: einladungscode }).maybeSingle()
      if (!aktiv) return
      if (error) {
        setMeldung(error.message)
        return
      }
      setEinladungsTisch(data)
      if (!data) {
        setMeldung('Die Einladung ist abgelaufen oder alle reservierten Plätze sind belegt.')
        setGewählterTisch((tisch) => tisch?.einladung === einladungscode ? null : tisch)
        setEinladungscode(null)
        const url = new URL(location.href)
        url.searchParams.delete(einladungParameter)
        history.replaceState(history.state, '', url)
      } else {
        setGewählterTisch((tisch) => tisch?.einladung === einladungscode ? tisch
          : { id: data.tisch_id, nummer: data.tisch_nummer, einsatz: data.einsatz, einladung: einladungscode })
      }
    }
    void laden()
    const timer = setInterval(laden, pollIntervall)
    return () => { aktiv = false; clearInterval(timer) }
  }, [benutzerId, einladungscode, ungueltigerEinladungscode, tischGewählt])

  const sitze = [...onlineSitzplaetze].sort((a, b) => a.platz_nummer - b.platz_nummer)
  const eigenerSitz = sitze.findIndex((platz) => platz.spieler_id === benutzerId)
  const sichtbareSitze = eigenerSitz < 0 || sitze.length !== 4
    ? []
    : [1, 2, 3, 0].map((abstand) => sitze[(eigenerSitz + abstand) % 4])
  const spielerNamen = sitzNamen.map((name, index) => sichtbareSitze[index]?.spieler_name || name)
  const nameFuer = (id) => anzeigename(onlineSpiel?.spielstatus?.spielerNamen?.[id] ||
    sitze.find((platz) => platz.spieler_id === id)?.spieler_name || 'Spieler')
  const kartengeber = onlineSpiel?.kartengeber_id ? nameFuer(onlineSpiel.kartengeber_id) : null

  const status = onlineSpiel?.spielstatus ?? {}
  const revision = status.revision
  const handId = status.handId
  const fertigIds = status.fertigIds ?? []
  const einzelnerVierling = istVierling(packs[0])
  const vierlingRestAbgelegt = einzelnerVierling && abgelegterVierling === packs[0]
  const normalePacksVoll = packs.every((pack) => pack.length === 3)
  const packsNachStaerke = packs.slice(0, 3).every((pack, index) => vergleichePacks(pack, packs[index + 1]) >= 0)
  const kannPacksAbgeben = einzelnerVierling ? vierlingRestAbgelegt :
    sortierteHand.length === 0 && (istVierling(packs[0])
      ? packs.slice(1).every((pack) => pack.length === 3)
      : normalePacksVoll && Boolean(ablegeKarte))
  const eigenePacksFertig = fertigIds.includes(benutzerId)
  const serverPhase = onlineSpiel?.phase === 'warten' ? 'bereit' : onlineSpiel?.phase ?? 'bereit'
  const verteilStart = Date.parse(status.verteilStart)
  const sortierEnde = Date.parse(onlineSpiel?.sortier_ende ?? onlineSpiel?.sortier_start)
  const sortierFrist = onlineSpiel?.sortier_ende ? sortierEnde
    : Number.isFinite(sortierEnde) ? sortierEnde + sortierdauer
      : verteilStart + deckGroesse * kartenIntervall + sortierdauer
  const verteilAktiv = serverPhase === 'verteilen' && Number.isFinite(verteilStart) && !eigenePacksFertig
  const verteilStatus = verteilung?.handId === handId ? verteilung?.status : null
  const verteilt = !verteilAktiv || verteilStatus === 'fertig'
  const animationLaeuft = verteilAktiv && !verteilt
  const phase = serverPhase === 'verteilen' && verteilt && handId && geladeneHand === handId && !eigenePacksFertig
    ? 'packs'
    : serverPhase
  const spielAbgeschlossen = ['auswertung', 'fertig', 'vierling'].includes(phase)
  const ziehungen = (status.ziehungen ?? []).filter((eintrag) => eintrag.spielerId)
  const gleichstandSpieler = status.gleichstandSpieler ?? []
  const runde = status.runde ?? 0
  const aufdeckReihenfolge = status.aufdeckReihenfolge ?? []
  const aufdeckPosition = status.aufdeckPosition ?? 0
  const letztesErgebnis = status.rundeErgebnisse?.at(-1)
  const letzterGewinner = phase === 'vierling' ? onlineSpiel?.kartengeber_id : letztesErgebnis?.gewinnerId
  const zeigtAktuellenGeber = animationLaeuft || ['bereit', 'neuerGeber', 'gezogen'].includes(phase)
  const geberAnzeigeId = spielAbgeschlossen ? letzterGewinner
    : zeigtAktuellenGeber ? onlineSpiel?.kartengeber_id : null
  const weiterIds = status.weiterIds ?? []
  const chat = useTischkommunikation(!training && tischGewählt && eigenerSitz >= 0 ? tischId : null, benutzerId, sitze[eigenerSitz]?.eintrittsnummer, phase, () => {
    const audio = kartenton.current?.audio
    if (audio?.state === 'running') spieleCharwaliTon('tischchat', audio)
  })
  const rueckmeldungen = training ? null : status.rueckmeldungen
  const rueckmeldungOffen = Boolean(rueckmeldungen && Object.keys(rueckmeldungen).length)
  const gemischterTisch = !training && sitze.some((platz) => platz.computer)
  const menschenAmTisch = sitze.filter((platz) => platz.spieler_id && !platz.computer)
  const suchtErsatz = !training && sitze.some(p => p.computer && p.spieler_name === 'Ersatz gesucht')
  const startPausiert = status.startRest != null
  const ersterMensch = [...menschenAmTisch].sort((a,b) =>
    (a.eintrittsnummer ?? Infinity) - (b.eintrittsnummer ?? Infinity) || a.platz_nummer - b.platz_nummer)[0]
  const andereStimmen = sitze.filter(({ spieler_id }) =>
    spieler_id && spieler_id !== letzterGewinner && weiterIds.includes(spieler_id)).length
  const kannWeiterspielen = training
    ? sitze.every((platz) => platz.bereit) && !weiterIds.includes(benutzerId)
    : Boolean(!rueckmeldungOffen && handId && letzterGewinner && sitze.length === 4 &&
    sitze.every((platz) => platz.spieler_id) && eigenerSitz >= 0 &&
    (gemischterTisch ? !weiterIds.includes(benutzerId)
      : benutzerId === letzterGewinner ? andereStimmen === 3 : !weiterIds.includes(benutzerId)))
  const naechsterAufdecker = aufdeckReihenfolge[aufdeckPosition]
  const naechsteRundeAb = status.rundeStartetAm
  const rundenPause = phase === 'runde' && aufdeckPosition === 0 &&
    Boolean(naechsteRundeAb) && freigegebeneRunde !== naechsteRundeAb
  const regulaeresSpielende = spielAbgeschlossen && phase !== 'vierling'
  const zeigtLetztePacks = Boolean(tischGewählt && sichtbareSitze.length === 4 &&
    regulaeresSpielende && handId && angezeigteAbschlusshand !== handId &&
    letztesErgebnis?.runde === 4 && letztesErgebnis.packs?.length === 4)
  const aktuelleAufdeckungen = regulaeresSpielende && !zeigtLetztePacks ? []
    : (rundenPause || zeigtLetztePacks ? letztesErgebnis?.packs : status.aktuelleAufdeckungen) ?? []
  const sichtbarerPackGewinner = phase === 'vierling' || rundenPause || zeigtLetztePacks
    ? letzterGewinner : null
  const markierterSpieler = spielAbgeschlossen ? letzterGewinner : sichtbarerPackGewinner
  const vierlingRang = status.vierlingRang
  const topf = status.topf ?? 0
  const ergebnisRunde = phase === 'vierling' ? 1
    : spielAbgeschlossen || rundenPause ? letztesErgebnis?.runde : null
  const nettogewinn = status.auszahlungen?.find(({ runde }) => runde === ergebnisRunde)?.netto
    ?? (phase === 'vierling' ? 4 * status.einsatzProSpieler : status.einsatzProSpieler)
  const zeigtSpielgebuehr = status.gebuehrProzent != null &&
    (phase === 'bereit' || phase === 'neuerGeber' || phase === 'gezogen' || animationLaeuft)
  const aufdeckenBis = training ? null : status.aufdeckenBis
  const serverJetzt = serveruhr ? serveruhr.zeit + (uhrzeit - serveruhr.lokal) : uhrzeit
  const bleibt = (frist) => Math.max(0, Math.ceil((Date.parse(frist) - serverJetzt) / 1000)) || 0
  const aufdeckSekunden = aufdeckenBis && !rundenPause ? Math.min(15, bleibt(aufdeckenBis)) : 0
  const kannAufdecken = phase === 'runde' && eigenerSitz >= 0 && !rundenPause &&
    (!aufdeckenBis || aufdeckSekunden > 0) && naechsterAufdecker === benutzerId
  const letzterAufdeckton = useRef(null)
  const verwarnungZeit = training ? null : status.letzteVerwarnung?.zeit

  useEffect(() => {
    if (!aufdeckenBis && !rueckmeldungOffen && !status.startBis) return
    const aktualisiereZeit = () => setUhrzeit(Date.now())
    const timer = setInterval(aktualisiereZeit, 100)
    aktualisiereZeit()
    return () => clearInterval(timer)
  }, [aufdeckenBis, rueckmeldungOffen, status.startBis])

  useEffect(() => {
    const vorher = letzterAufdeckton.current
    const gleicherZug = Boolean(aufdeckenBis && !rundenPause && vorher?.bis === aufdeckenBis && !vorher.pause)
    letzterAufdeckton.current = {
      bis: aufdeckenBis,
      sekunden: gleicherZug ? Math.min(vorher.sekunden, aufdeckSekunden) : aufdeckSekunden,
      warnung: verwarnungZeit,
      pause: rundenPause,
    }
    const audio = kartenton.current?.audio
    if (!vorher || audio?.state !== 'running') return
    if (verwarnungZeit && verwarnungZeit !== vorher.warnung) spieleCharwaliTon('aufdeckwarnung', audio)
    else if (gleicherZug && vorher.sekunden > aufdeckSekunden) spieleCharwaliTon('aufdecktick', audio)
  }, [aufdeckenBis, aufdeckSekunden, verwarnungZeit, rundenPause])
  const geberSitz = sichtbareSitze.findIndex((platz) => platz.spieler_id === onlineSpiel?.kartengeber_id)

  const beobachteterTischId = tischId ?? gewählterTisch?.id

  useEffect(() => {
    const id = beobachteterTischId
    if (!benutzerId || !id) return

    let aktiv = true
    let laedt = false
    let erneut = false
    let naechsteBereinigung = 0
    let letzteHandId
    let kurzeAbfrage = false
    const laden = async () => {
      if (!aktiv) return
      if (laedt) {
        erneut = true
        return
      }
      laedt = true
      try {
        do {
          erneut = false
          if (Date.now() >= naechsteBereinigung) {
            naechsteBereinigung = Date.now() + 30000
            const { error } = await supabase.rpc('charwali_tisch_vorschau_aktualisieren', { p_tisch_id: id })
            if (!aktiv) return
            if (error) setMeldung('Tisch konnte nicht geprüft werden: ' + error.message)
          }
          const [plaetze, spiel, laenderAntwort, reserviert] = await Promise.all([
            supabase.from('charwali_sitzplaetze').select(sitzSpalten).eq('tisch_id', id).order('platz_nummer'),
            supabase.from('charwali_spiele').select('*').eq('tisch_id', id).maybeSingle(),
            supabase.rpc('charwali_tischlaender', { p_tisch_id: id }),
            supabase.rpc('charwali_tischbelegung', { p_tisch_id: id }),
          ])
          if (!aktiv) return
          const tischInfo = reserviert.data?.find((tisch) => tisch.tisch_id === id)
          const zeit = Date.parse(tischInfo?.serverzeit)
          if (!reserviert.error) setTischReserviert(tischInfo?.reserviert ?? 0)
          if (Number.isFinite(zeit)) {
            const lokal = Date.now()
            setServeruhr({ zeit, lokal })
            setUhrzeit(lokal)
          }
          const sitztHier = plaetze.data?.some(({ spieler_id }) => spieler_id === benutzerId)
          if (tischId && !plaetze.error && !sitztHier) {
            const audio = kartenton.current?.audio
            if (audio?.state === 'running') spieleCharwaliTon('aufdeckwarnung', audio)
            const abbruch = spiel.data?.spielstatus?.letzterAbbruch
            setTischId(null)
            setGewählterTisch(null)
            setOnlineSitzplaetze([])
            setOnlineSpiel(null)
            gespeicherterTisch(benutzerId, null)
            setMeldung(abbruch?.spielerIds.includes(benutzerId)
              ? 'Alle Aufdeckfristen wurden versäumt. Der restliche Topf wurde als Gebühr verbucht.'
              : 'Dein Sitzplatz wurde freigegeben.')
            return
          }
          const fristen = Object.values(spiel.data?.spielstatus?.rueckmeldungen ?? {})
          const ersatzOffen = Boolean(spiel.data?.spielstatus?.ersatzSitze)
          const inAufdeckung = spiel.data?.phase === 'runde'
          const jetzt = Number.isFinite(zeit) ? zeit : Date.now()
          kurzeAbfrage = inAufdeckung || fristen.length > 0 || ersatzOffen || spiel.data?.phase === 'verteilen'
          const computerAmTisch = plaetze.data?.some((platz) => platz.computer)
          const startet = ['bereit','warten','neuerGeber'].includes(spiel.data?.phase) || !spiel.data
          const faellig = spiel.data?.spielstatus?.startRest == null &&
            (!spiel.data?.spielstatus?.startBis || jetzt >= Date.parse(spiel.data.spielstatus.startBis))
          kurzeAbfrage ||= startet && (spiel.data?.spielstatus?.handId ||
            (spiel.data?.spielstatus?.startBis && Date.parse(spiel.data.spielstatus.startBis) - jetzt < 3000))
          const computerZug = (startet && faellig) || computerAmTisch && (
            plaetze.data.some(p => p.computer && p.spieler_name === 'Ersatz gesucht') ||
            ['verteilen', 'neuerGeber'].includes(spiel.data?.phase) ||
            (inAufdeckung && plaetze.data.some((platz) => platz.computer &&
              platz.spieler_id === spiel.data.spielstatus?.aufdeckReihenfolge?.[spiel.data.spielstatus?.aufdeckPosition]))
          )
          if (sitztHier && computerZug) {
            const { error: startFehler } = await supabase.rpc('charwali_spiel_aktion', {
              p_tisch_id: id, p_revision: null, p_aktion: 'computer_pruefen', p_argumente: {},
            })
            if (aktiv && startFehler) setMeldung(startFehler.message)
            if (!aktiv) return
          }
          if (sitztHier && (inAufdeckung || fristen.length > 0 || ersatzOffen)) {
            const frist = Date.parse(spiel.data.spielstatus.aufdeckenBis)
            if ((inAufdeckung && (!frist || jetzt >= frist)) || ersatzOffen ||
                fristen.some((ende) => jetzt >= Date.parse(ende))) {
              await supabase.rpc('charwali_spiel_aktion', {
                p_tisch_id: id, p_revision: null, p_aktion: 'aufdeckfrist_pruefen', p_argumente: {},
              })
              if (!aktiv) return
            }
          }
          if (spiel.data?.phase === 'verteilen' && sitztHier &&
              (!spiel.data.sortier_ende || (Number.isFinite(zeit) ? zeit : Date.now()) >= Date.parse(spiel.data.sortier_ende))) {
            const { error } = await supabase.rpc('charwali_spiel_aktion', {
              p_tisch_id: id, p_revision: null, p_aktion: 'sortierfrist_pruefen', p_argumente: {},
            })
            if (!aktiv) return
            if (error) setMeldung(error.message)
          }
          if (!plaetze.error) {
            const profileNachSpieler = new Map(laenderAntwort.data?.map((eintrag) =>
              [eintrag.spieler_id, eintrag]))
            setOnlineSitzplaetze((bisher) => {
              const vorher = new Map(bisher.map((platz) => [platz.spieler_id, platz]))
              const profile = laenderAntwort.error ? vorher : profileNachSpieler
              return plaetze.data.map((platz) => ({
                ...platz,
                land_code: profile.get(platz.spieler_id)?.land_code,
                profilfoto: profile.get(platz.spieler_id)?.profilfoto,
              }))
            })
          }
          if (!spiel.error) {
            const neueHandId = spiel.data?.spielstatus?.handId
            if (neueHandId !== letzteHandId) {
              letzteHandId = neueHandId
              setGeladeneHand(null)
              setSortierteHand([])
              setPacks(leerePacks())
              setAblegeKarte(null)
              setGezogeneKarteId(null)
            }
            setOnlineSpiel(spiel.data)
          }
          if (plaetze.error || spiel.error) {
            setMeldung('Tisch konnte nicht synchronisiert werden: ' + (plaetze.error ?? spiel.error).message)
          }
        } while (aktiv && erneut)
      } finally {
        laedt = false
      }
    }

    aktualisieren.current = laden
    const kanal = supabase.channel(`charwali-tisch-${id}`)
    for (const table of ['charwali_spiele', 'charwali_sitzplaetze']) {
      kanal.on('postgres_changes', {
        event: '*', schema: 'public', table, filter: `tisch_id=eq.${id}`,
      }, laden)
    }
    kanal.subscribe((verbindung) => {
      if (verbindung === 'SUBSCRIBED') laden()
    })
    laden()
    let intervall
    const zyklus = async () => {
      try {
        await laden()
      } finally {
        if (aktiv) intervall = setTimeout(zyklus, kurzeAbfrage ? 450 : pollIntervall)
      }
    }
    intervall = setTimeout(zyklus, 450)
    const beimSichtbarwerden = () => {
      if (!document.hidden) laden()
    }
    document.addEventListener('visibilitychange', beimSichtbarwerden)

    return () => {
      aktiv = false
      aktualisieren.current = () => {}
      clearTimeout(intervall)
      document.removeEventListener('visibilitychange', beimSichtbarwerden)
      supabase.removeChannel(kanal)
    }
  }, [benutzerId, beobachteterTischId, tischId])

  useEffect(() => {
    if (!benutzerId || !tischId) return
    const lebenszeichen = () => supabase.from('charwali_sitzplaetze')
      .update({ zuletzt_aktiv: new Date().toISOString() })
      .eq('tisch_id', tischId)
      .eq('spieler_id', benutzerId)
      .then(({ error }) => {
        if (error) console.error('Lebenszeichen fehlgeschlagen:', error.message)
      })
    lebenszeichen()
    const intervall = setInterval(lebenszeichen, 15000)
    const sichtbar = () => { if (!document.hidden) lebenszeichen() }
    document.addEventListener('visibilitychange', sichtbar)
    window.addEventListener('online', lebenszeichen)
    return () => {
      clearInterval(intervall)
      document.removeEventListener('visibilitychange', sichtbar)
      window.removeEventListener('online', lebenszeichen)
    }
  }, [benutzerId, tischId])

  useEffect(() => {
    if (!verteilAktiv || !handId) return

    const wartezeit = verteilStart - Date.now()
    // Eine bereits abgeschlossene Verteilung beim Wiedereintritt nicht wiederholen.
    const abgeschlossen = wartezeit <= -deckGroesse * kartenIntervall
    const timer = setTimeout(() => setVerteilung({ handId, status: abgeschlossen ? 'fertig' : 'laeuft' }),
      Math.max(0, wartezeit))
    return () => clearTimeout(timer)
  }, [handId, verteilAktiv, verteilStart])

  useEffect(() => {
    if (!verteilAktiv || verteilStatus !== 'laeuft') return

    const ton = kartenton.current
    const quellen = []
    if (ton?.aufnahme && ton.audio.state === 'running') {
      const beginn = ton.audio.currentTime
      for (let nummer = 0; nummer < deckGroesse; nummer += 1) {
        const quelle = ton.audio.createBufferSource()
        quelle.buffer = ton.aufnahme
        quelle.connect(ton.audio.destination)
        quelle.start(beginn + nummer * kartenIntervall / 1000)
        quellen.push(quelle)
      }
    }

    return () => {
      for (const quelle of quellen) quelle.stop()
    }
  }, [verteilAktiv, verteilStatus])

  useEffect(() => {
    if (!zeigtLetztePacks) return
    const timer = setTimeout(() => setAngezeigteAbschlusshand(handId), anzeigedauerLetzteRunde)
    return () => clearTimeout(timer)
  }, [handId, zeigtLetztePacks])

  useEffect(() => {
    if (!rundenPause) return
    const timer = setTimeout(() => setFreigegebeneRunde(naechsteRundeAb),
      Math.max(0, Date.parse(naechsteRundeAb) - (training || !serveruhr ? Date.now() :
        serveruhr.zeit + (Date.now() - serveruhr.lokal))))
    return () => clearTimeout(timer)
  }, [naechsteRundeAb, rundenPause, training, serveruhr])

  const trainingshand = trainingsstand?.hand
  useEffect(() => {
    if (!training || !verteilt || serverPhase !== 'verteilen' || geladeneHand === handId ||
        eigenePacksFertig || !trainingshand?.karten) return
    const entwurf = trainingshand.entwurf
    const einsortiert = new Set(entwurf.flat().map(({ id }) => id))
    const rest = sortiereHand(trainingshand.karten.filter(({ id }) => !einsortiert.has(id)))
    gespeicherterSortierEntwurf.current = JSON.stringify(entwurf.map((pack) => pack.map(({ id }) => id)))
    setPacks(entwurf)
    setAblegeKarte(null)
    setGezogeneKarteId(null)
    setSortierteHand(rest)
    setGeladeneHand(handId)
    setMeldung('Sortiere deine Karten von stark nach schwach.')
  }, [training, verteilt, serverPhase, geladeneHand, handId, eigenePacksFertig, trainingshand])

  useEffect(() => {
    if ((!trainingsraum && !tischId) || phase !== 'packs') return
    const ids = packs.map((pack) => pack.map(({ id }) => id))
    const entwurf = JSON.stringify(ids)
    if (entwurf === gespeicherterSortierEntwurf.current) return
    gespeicherterSortierEntwurf.current = entwurf
    const argumente = { handId, packs: ids }
    const senden = async () => {
      const { error, data } = trainingsraum
        ? await trainingAnfragen('entwurf', trainingsraum, null, argumente)
        : await supabase.rpc('charwali_spiel_aktion', {
          p_tisch_id: tischId, p_revision: null, p_aktion: 'packs_entwurf', p_argumente: argumente,
        })
      if ((error || !data?.erfolg) && gespeicherterSortierEntwurf.current === entwurf) {
        gespeicherterSortierEntwurf.current = null
        if (!trainingsraum) setMeldung(error?.message ?? data?.meldung)
      }
    }
    sortierEntwurfWarteschlange.current = sortierEntwurfWarteschlange.current.then(senden).catch(() => {
      if (gespeicherterSortierEntwurf.current === entwurf) gespeicherterSortierEntwurf.current = null
    })
  }, [trainingsraum, tischId, phase, handId, packs, trainingshand, trainingAnfragen, onlineSpiel])

  const trainingsAuszahlungen = training ? status.auszahlungen?.length : null
  const letzteTrainingsaufdeckung = useRef(null)
  const aufgedeckteTrainingspacks = phase === 'runde' ? runde * 4 + aufdeckPosition
    : spielAbgeschlossen ? (trainingsAuszahlungen ?? 0) * 4 : 0
  useEffect(() => {
    if (!training || !handId) {
      letzteTrainingsaufdeckung.current = null
      return
    }
    const vorher = letzteTrainingsaufdeckung.current
    letzteTrainingsaufdeckung.current = { handId, anzahl: aufgedeckteTrainingspacks }
    const audio = kartenton.current?.audio
    if (vorher?.handId !== handId || vorher.anzahl >= aufgedeckteTrainingspacks || audio?.state !== 'running') return
    const gewinn = aufgedeckteTrainingspacks % 4 === 0
    spieleCharwaliTon(gewinn ? 'gewinnerPack' : 'normal', audio)
    if (gewinn) spieleCharwaliTon('token', audio)
  }, [training, handId, aufgedeckteTrainingspacks])

  useEffect(() => {
    if (!benutzerId || !tischId || serverPhase !== 'verteilen' || !handId || eigenePacksFertig || !verteilt) return

    let aktiv = true
    let laedt = false
    const laden = async () => {
      if (!aktiv || laedt) return
      laedt = true
      const { data, error } = await supabase.from('charwali_spieler_karten')
        .select('karten,sortier_entwurf')
        .eq('tisch_id', tischId)
        .eq('spieler_id', benutzerId)
        .maybeSingle()
      laedt = false
      if (!aktiv) return
      if (error || data?.karten?.length !== 13) {
        setMeldung('Deine Karten werden erneut geladen.')
        return
      }

      clearInterval(intervall)
      const entwurf = data.sortier_entwurf
      const einsortiert = new Set(entwurf.flat().map(({ id }) => id))
      gespeicherterSortierEntwurf.current = JSON.stringify(entwurf.map((pack) => pack.map(({ id }) => id)))
      setPacks(entwurf)
      setAblegeKarte(null)
      setGezogeneKarteId(null)
      setSortierteHand(sortiereHand(data.karten.filter(({ id }) => !einsortiert.has(id))))
      setGeladeneHand(handId)
      setMeldung('Sortiere deine Karten von stark nach schwach.')
    }
    const intervall = setInterval(laden, pollIntervall)
    laden()
    return () => {
      aktiv = false
      clearInterval(intervall)
    }
  }, [benutzerId, tischId, serverPhase, handId, eigenePacksFertig, verteilt])

  useEffect(() => {
    if (phase !== 'packs' || !Number.isFinite(sortierFrist)) return

    const aktualisiereUhr = () => {
      const rest = Math.max(0, Math.ceil((sortierFrist - Date.now()) / 1000))
      setSortierZeit(rest)
      if (rest === 0) clearInterval(timer)
    }
    const timer = setInterval(aktualisiereUhr, 1000)
    aktualisiereUhr()
    return () => clearInterval(timer)
  }, [phase, handId, sortierFrist])

const [authMeldung, setAuthMeldung] = useState('')
const profilAbruf = useRef(0)
const eigenesProfilfoto = profil?.id === benutzerId ? profil?.profilfoto : null
const spielerFotos = sichtbareSitze.map((sitz) =>
  sitz.spieler_id && (sitz.spieler_id === benutzerId ? eigenesProfilfoto : sitz.profilfoto))

const [profilSchritt, setProfilSchritt] = useState(() => Boolean(benutzerId && profilNachLogin.current === benutzerId && !gespeicherterTisch(benutzerId)))
const [fotoSpeichert, setFotoSpeichert] = useState(false)
const fotoSperre = useRef(false)
const [authLaden, setAuthLaden] = useState(false)
const [volljaehrig, setVolljaehrig] = useState(false)
const [bedingungenAkzeptiert, setBedingungenAkzeptiert] = useState(false)
const [guthabenVersion, setGuthabenVersion] = useState(0)

  useEffect(() => {
    if (!benutzerId) return
    let aktiv = true
    let laedt = false
    const laden = async () => {
      if (laedt) return
      laedt = true
      const abruf = profilAbruf.current
      try {
        const { data, error, status } = await spielerprofilLaden(benutzerId)
        if (!aktiv || abruf !== profilAbruf.current) return
        if (error || !data?.spieler_name) {
          setAuthMeldung(lesefehler('Spielerprofil', error, status))
          return
        }
        setProfil({ ...data, id: benutzerId })
      } finally {
        laedt = false
      }
    }
    void laden()
    const timer = setInterval(laden, pollIntervall)
    return () => { aktiv = false; clearInterval(timer) }
  }, [benutzerId])

  useEffect(() => {
    if (!benutzerId) return
    let aktiv = true
    const laden = async () => {
      const { data, error, status } = await supabase.from('spielstaende')
        .select('spielstand').eq('id', benutzerId).maybeSingle()
      if (!aktiv) return
      if (error || data?.spielstand?.token == null) {
        setGuthaben(null)
        setAuthMeldung(lesefehler('Token-Guthaben', error, status))
        return
      }
      setGuthaben({ benutzerId, token: data.spielstand.token })
    }
    laden()
    const intervall = tischId && spielAbgeschlossen ? setInterval(laden, pollIntervall) : null
    return () => {
      aktiv = false
      clearInterval(intervall)
    }
  }, [benutzerId, tischId, handId, topf, spielAbgeschlossen, guthabenVersion, trainingsAuszahlungen])

  const token = guthaben?.benutzerId === benutzerId ? guthaben?.token : null
  const zuWenigToken = token != null && Number(token) < gewählterTisch?.einsatz
  const einsatzVerfuegbar = training || (token != null && Number(token) >= gewählterTisch?.einsatz)

function bestaetigungenZuruecksetzen() {
  setVolljaehrig(false)
  setBedingungenAkzeptiert(false)
}

const registrieren = async (event) => {
  event.preventDefault()
  if (authLaden) return
  const form = event.currentTarget
  const daten = new FormData(form)
  const name = nameVorbereiten(String(daten.get('spielername') ?? ''))
  const mail = String(daten.get('email') ?? '').trim()
  const passwort = String(daten.get('password') ?? '')

  setAuthLaden(true)
  setAuthMeldung('')

  if (!volljaehrig || !bedingungenAkzeptiert) {
    setAuthMeldung('Bitte bestätige deine Volljährigkeit und die Nutzungsbedingungen.')
    setAuthLaden(false)
    return
  }

  if (!name || !mail || !passwort) {
    setAuthMeldung('Bitte Spielername, E-Mail und Passwort eingeben.')
    setAuthLaden(false)
    return
  }

  const fehler = namensfehler(name) || passwortfehler(passwort)
  if (fehler) {
    setAuthMeldung(fehler)
    setAuthLaden(false)
    return
  }

  const { error } = await supabase.auth.signUp({
    email: mail,
    password: passwort,
    options: {
      data: {
        spieler_name: name,
        volljaehrigkeit_bestaetigt: volljaehrig,
        nutzungsbedingungen_akzeptiert: bedingungenAkzeptiert,
        nutzungsbedingungen_version: nutzungsbedingungenVersion,
      },
    },
  })

  setAuthLaden(false)

  if (error) {
    setAuthMeldung(
      error.message.includes('charwali_profile_spieler_name_normalisiert_key') ||
      error.message.includes('Dieser Spielername ist bereits vergeben')
        ? nameVergeben
        : 'Registrierung fehlgeschlagen: ' + error.message
    )
    return
  }

  bestaetigungenZuruecksetzen()
  form.elements.namedItem('password').value = ''
  setAuthMeldung('Registrierung erfolgreich.')
}
const anmelden = async (event) => {
  event.preventDefault()
  const formular = new FormData(event.currentTarget)
  const adresse = String(formular.get('email') ?? '').trim()
  const kennwort = String(formular.get('password') ?? '')
  const name = nameVorbereiten(String(formular.get('spielername') ?? ''))
  if (hilfe.bekannt && adresse !== hilfe.adresse.trim()) {
    setAuthMeldung('Bitte prüfe die E-Mail-Adresse und den Spielernamen.')
    return
  }
  if (!name || !adresse || !kennwort) {
    setAuthMeldung('Bitte Spielername, E-Mail und Passwort eingeben.')
    return
  }
  const fehler = passwortfehler(kennwort)
  if (fehler) {
    setAuthMeldung(fehler)
    return
  }
  setAuthLaden(true)
  setAuthMeldung('')

  const pruefClient = anmeldePruefClient()
  let uebernommen = false
  let pruefSitzung
  try {
    const { data, error } = await pruefClient.auth.signInWithPassword({
      email: adresse,
      password: kennwort,
    })
    pruefSitzung = data.session
    if (error) {
      setAuthMeldung(error.code === 'invalid_credentials'
        ? 'Anmeldung abgelehnt. Bitte prüfe die E-Mail-Adresse deines Spielerkontos und dein Passwort.'
        : error.message)
      return
    }
    if (!pruefSitzung || !data.user) {
      setAuthMeldung('Die Anmeldung konnte nicht abgeschlossen werden. Bitte versuche es erneut.')
      return
    }

    const { data: profil, error: profilfehler, status } =
      await pruefClient.rpc('charwali_konto_status')
    if (profilfehler || !profil?.spieler_name) {
      setAuthMeldung(lesefehler('Spielerprofil', profilfehler, status))
      return
    }
    if (nameVorbereiten(profil.spieler_name) !== name) {
      setAuthMeldung('Der Spielername passt nicht zu diesem Konto.')
      return
    }

    merkWunsch.current = { adresse: adresse.toLowerCase(), merken: hilfe.merken }
    profilNachLogin.current = data.user.id
    const { error: sitzungsfehler } = await supabase.auth.setSession(pruefSitzung)
    if (sitzungsfehler) {
      setAuthMeldung('Die Anmeldung konnte nicht abgeschlossen werden. Bitte versuche es erneut.')
      return
    }
    uebernommen = true
  } catch {
    setAuthMeldung('Die Anmeldung konnte nicht abgeschlossen werden. Bitte versuche es erneut.')
  } finally {
    if (!uebernommen) profilNachLogin.current = null
    if (pruefSitzung && !uebernommen) void pruefClient.auth.signOut({ scope: 'local' })
    setAuthLaden(false)
  }
}

  const abmelden = async () => {
    const { error } = await supabase.auth.signOut({ scope: 'local' })
    if (error) {
      setAuthMeldung(error.message)
      return
    }
    profilNachLogin.current = null
    setGuthaben(null)
    setTische(null)
    setProfil(null)
    setProfilEntwurf(null)
    setHatSitz(null)
    tischZuruecksetzen()
  }

  async function profilSpeichern(event) {
    event.preventDefault()
    if (!profilEntwurf || !benutzerId || profil?.id !== benutzerId || tischId || gewählterTisch || hatSitz !== false || fotoSperre.current) return

    const name = profilEntwurf.spieler_name === profil.spieler_name
      ? profil.spieler_name : nameVorbereiten(profilEntwurf.spieler_name)
    const fehler = name === profil.spieler_name ? '' : namensfehler(name)
    setProfilFehler(fehler)
    if (fehler) return

    await tischAktion(async () => {
      const { data, error } = await supabase.rpc('charwali_profil_speichern', {
        p_spieler_name: name,
        p_land_code: profilEntwurf.land_code || null,
      }).single()
      if (error) {
        setProfilFehler(error.code === '23505' ? nameVergeben : error.message)
        return
      }
      profilAbruf.current += 1
      setProfil((bisher) => ({ ...bisher, ...data, id: benutzerId }))
      setProfilEntwurf(null)
      setAuthMeldung('Profil gespeichert.')
    })
  }

  function tischZuruecksetzen() {
    if (benutzerId) gespeicherterTisch(benutzerId, null)
    setTischId(null)
    setGewählterTisch(null)
    setEinladungsTisch(null)
    if (einladungscode) {
      setEinladungscode(null)
      const url = new URL(location.href)
      url.searchParams.delete(einladungParameter)
      history.replaceState(history.state, '', url)
    }
    setOnlineSpiel(null)
    setOnlineSitzplaetze([])
    setGeladeneHand(null)
    setVerteilung(null)
    setFreigegebeneRunde(null)
    setSortierZeit(null)
    setMeldung('')
    setSortierteHand([])
    setPacks(leerePacks())
    setAblegeKarte(null)
    setAbgelegterVierling(null)
    setGezogeneKarteId(null)
  }

  async function tischAktion(aktion) {
    if (laufendeAktion.current) return false
    laufendeAktion.current = true
    setBeschaeftigt(true)
    try {
      return await aktion()
    } finally {
      laufendeAktion.current = false
      setBeschaeftigt(false)
    }
  }

  async function spielAktion(aktion, argumente = {}, danach, id = trainingsraum ?? tischId) {
    if (!id || eigenerSitz < 0) return false

    return tischAktion(async () => {
      const { data, error } = training
        ? await trainingAnfragen(aktion, id, null, { ...argumente, revision })
        : await supabase.rpc('charwali_spiel_aktion', {
          p_tisch_id: id,
          p_revision: revision ?? null,
          p_aktion: aktion,
          p_argumente: argumente,
        })
      if (error || !data?.erfolg) {
        setMeldung(error?.code === 'PGRST202'
          ? 'Die Multiplayer-Funktion fehlt in Supabase.'
          : error?.message ?? data?.meldung ?? 'Die Spielaktion konnte nicht bestätigt werden.')
        await aktualisieren.current()
        return false
      }

      setMeldung(data.meldung ?? '')
      if (danach) danach()
      else await aktualisieren.current()
      return true
    })
  }

  function weiterSpielen() {
    if (spielAbgeschlossen && kannWeiterspielen && einsatzVerfuegbar) {
      return spielAktion('weiterspielen', { handId })
    }
  }

  function einzeltrainingAbbrechen() {
    if (!training || trainingsstand.menschen !== 1 || eigenerSitz < 0) return false
    return tischAktion(async () => {
      const { data, error } = await trainingAnfragen('einzelabbruch', trainingsraum, null, { handId })
      if (error || !data?.erfolg || data.raum !== null) return false
      tischZuruecksetzen()
      setMeldung('Einzeltraining abgebrochen.')
      window.scrollTo(0, 0)
      return true
    })
  }

  function neuesSpiel() {
    if (!training && handId && !spielAbgeschlossen) {
      if (window.confirm('Tisch verlassen? 30 Sekunden lang kann ein Mensch deine Karten übernehmen, danach spielt ein Computer. Der Einsatz bleibt im Topf. Bereits ausgezahlte Gewinne bleiben dir erhalten. Noch nicht ausgezahlte Gewinne gehen bei Gewinn an den Ersatz.')) {
        return spielAktion('verlassen', {}, tischZuruecksetzen)
      }
      return
    }
    if (spielAbgeschlossen || phase === 'trainingWarten' || (phase === 'bereit' && !handId)) {
      return spielAktion('verlassen', {}, tischZuruecksetzen)
    }
  }

  function kartentonAktivieren() {
    const Audio = window.AudioContext || window.webkitAudioContext
    if (Audio) {
      if (!kartenton.current) {
        const ton = { audio: new Audio(), aufnahme: null }
        kartenton.current = ton
        fetch(kartentonUrl)
          .then((antwort) => antwort.arrayBuffer())
          .then((daten) => ton.audio.decodeAudioData(daten))
          .then((aufnahme) => { ton.aufnahme = aufnahme })
          .catch(() => {})
      }
      kartenton.current.audio.resume().catch(() => {})
    }
  }

  function trainingOeffnen(aktion, raum, anzahl) {
    kartentonAktivieren()
    return tischAktion(async () => {
      const { data, error } = await trainingAnfragen(aktion, raum, anzahl)
      if (!error && data?.raum) {
        setMeldung('')
        spieleCharwaliTon('eroeffnung')
      }
    })
  }

  function ersatzUebernehmen(tisch) {
    return tischAktion(async () => {
      const { data, error } = await supabase.rpc('charwali_ersatz_sofort', { ziel: tisch.id })
      if (error || !data?.[0]?.tisch_id) {
        setMeldung(error?.message ?? 'Dieser Platz ist bereits vergeben.')
        return
      }
      gespeicherterTisch(benutzerId, tisch.id)
      setGewählterTisch(tischAuswahl(tisch))
      setTischId(tisch.id)
      setMeldung('Platz übernommen. Ein laufender Einsatz bleibt im Topf.')
    })
  }

  function spielBetreten(auswahl = gewählterTisch) {
    if (!auswahl || !benutzerId) return
    kartentonAktivieren()
    return tischAktion(async () => {
      const { data, error } = auswahl.einladung
        ? await supabase.rpc('charwali_tischeinladung_beitreten', { p_code: auswahl.einladung })
        : await supabase.rpc('charwali_tisch_beitreten', { p_tisch_nummer: auswahl.nummer })
      const platz = data?.[0]
      if (error || !platz?.tisch_id) {
        if (error?.message === wartungsmeldung || error?.code === 'P0002') tischZuruecksetzen()
        setMeldung(error?.message ?? 'Es wurde kein Sitzplatz zugewiesen.')
        return
      }

      gespeicherterTisch(benutzerId, platz.tisch_id)
      setGewählterTisch(auswahl)
      setTischId(platz.tisch_id)
      if (auswahl.einladung) {
        setEinladungscode(null)
        setEinladungsTisch(null)
        const url = new URL(location.href)
        url.searchParams.delete(einladungParameter)
        history.replaceState(history.state, '', url)
      }
      spieleCharwaliTon('eroeffnung')
      setMeldung(`Du sitzt an Tisch ${auswahl.kennung ?? auswahl.nummer}, Platz ${platz.platz_nummer}.`)
    })
  }

  function anderenTischWaehlen() {
    if (eigenerSitz >= 0) {
      return spielAktion('verlassen', {}, tischZuruecksetzen, gewählterTisch?.id)
    }
    tischZuruecksetzen()
  }

  // Karte aus der Hand in eines der vier Packs legen.
 function kartePackHinzufuegen(karte, packIndex) {
  if (phase !== 'packs') return
  if (packIndex < 0 || packIndex > 3) return

  if (!sortierteHand.some((k) => k.id === karte.id)) return

  // Pack 1 darf vier Karten enthalten, Pack 2–4 jeweils drei.
  const maximaleKartenanzahl = packIndex === 0 ? 4 : 3

  if (packs[packIndex].length >= maximaleKartenanzahl) {
    setMeldung('Dieses Pack ist bereits voll.')
    return
  }

  // Die vierte Karte in Pack 1 muss den gleichen Rang haben.
  if (
    packIndex === 0 &&
    packs[0].length === 3 &&
    !packs[0].every((k) => k.rang === karte.rang)
  ) {
    setMeldung('Die vierte Karte in Pack 1 muss den gleichen Rang haben.')
    return
  }

  const neuePacks = packs.map((pack, index) =>
    index === packIndex ? [...pack, karte] : pack,
  )

  const neueHand = sortiereHand(
    sortierteHand.filter((k) => k.id !== karte.id),
  )

  setPacks(neuePacks)
  setSortierteHand(neueHand)
  setGezogeneKarteId(null)
  setAblegeKarte(null)

  setMeldung(
    'Karte in Pack ' +
      (packIndex + 1) +
      ' gelegt. Noch ' +
      neueHand.length +
      ' Karten in deiner Hand.',
  )
}
  function entferneAusPack(karte, packIndex) {
    if (phase !== 'packs') return

    const neuePacks = packs.map((pack, index) =>
      index === packIndex
        ? pack.filter((k) => k.id !== karte.id)
        : pack,
    )

    setPacks(neuePacks)
    setSortierteHand((alt) => sortiereHand([...alt, karte]))
    setAblegeKarte(null)
    setMeldung(
      'Karte zurückgenommen. Du kannst sie in ein anderes Pack legen.',
    )
  }

  function handleDragStart(karte, quelle) {
    setGezogeneKarteId(karte.id)

    setMeldung(
      quelle === 'hand'
        ? `Du ziehst Karte ${karte.name} ${kartenfarbe(karte)}. Lege sie in ein Pack.`
        : `Du ziehst Karte ${karte.name} ${kartenfarbe(karte)} aus einem Pack.`,
    )
  }

  function handleDropInPack(event, packIndex) {
  event.preventDefault()

  const id =
    event.dataTransfer.getData('text/plain') || gezogeneKarteId

  if (!id) return

  const karteAusHand = sortierteHand.find((k) => k.id === id)

  if (karteAusHand) {
    kartePackHinzufuegen(karteAusHand, packIndex)
    return
  }

  if (packIndex === 4) {
    setMeldung('Bitte lege Karten aus deiner Hand in den Vierling.')
    return
  }

  const alterPackIndex = packs.findIndex((pack) =>
    pack.some((k) => k.id === id),
  )

  if (alterPackIndex < 0 || alterPackIndex === packIndex) return

  const maximaleKartenanzahl = packIndex === 0 ? 4 : 3

  if (packs[packIndex].length >= maximaleKartenanzahl) {
    setMeldung('Dieses Pack ist bereits voll.')
    return
  }

  const karte = packs[alterPackIndex].find((k) => k.id === id)
if (
  packIndex === 0 &&
  packs[0].length === 3 &&
  !packs[0].every((k) => k.rang === karte.rang)
) {
  setMeldung('Die vierte Karte in Pack 1 muss den gleichen Rang haben.')
  return
}
  const neuePacks = packs.map((pack, index) => {
    if (index === alterPackIndex) {
      return pack.filter((k) => k.id !== id)
    }
    if (index === packIndex) {
      return [...pack, karte]
    }
    return pack
  })

  setPacks(neuePacks)
  setAblegeKarte(null)
  setGezogeneKarteId(null)
  setMeldung('Karte verschoben.')
}
  function handleDropZurHand(event) {
    event.preventDefault()

    const id =
      event.dataTransfer.getData('text/plain') || gezogeneKarteId

    if (!id) return

    const packIndex = packs.findIndex((pack) =>
      pack.some((k) => k.id === id),
    )

    if (packIndex < 0) return

    const karte = packs[packIndex].find((k) => k.id === id)

    entferneAusPack(karte, packIndex)
    setGezogeneKarteId(null)
  }

  function karteAblegen() {
    if (phase !== 'packs') return
    if (einzelnerVierling) {
      setSortierteHand(sortiereHand([...sortierteHand, ...packs.slice(1).flat()]))
      setPacks([packs[0], [], [], []])
      setAbgelegterVierling(packs[0])
      setGezogeneKarteId(null)
      setMeldung('Die neun Restkarten wurden abgelegt. Du kannst jetzt die Runde starten.')
      return
    }
    if (sortierteHand.length !== 1 || !normalePacksVoll) return

    if (!packsNachStaerke) {
      setMeldung('Falsche Reihenfolge! Bitte zuerst die Packs korrigieren.')
      return
    }

    setAblegeKarte(sortierteHand[0])
    setSortierteHand([])
    setMeldung('Die letzte Karte wurde abgelegt. Du kannst jetzt die Runden starten.')
  }

  function starteRunden() {
    if (phase !== 'packs') return

    if (!kannPacksAbgeben) {
      setMeldung('Bitte sortiere deine Karten und lege die Restkarten ab.')
      return
    }
    if (!einzelnerVierling && !packsNachStaerke) {
      setMeldung('Falsche Reihenfolge! Ein stärkeres Pack muss weiter vorne liegen.')
      return
    }

    return spielAktion('packs_speichern', {
      handId,
      packs: packs.map((pack) => pack.map((karte) => karte.id)),
    })
  }

  function spieleCharwaliTon(art, vorhandenerKontext) {
  const Audio = window.AudioContext || window.webkitAudioContext
  if (!Audio) return
  const audio = vorhandenerKontext ?? new Audio()

  const toene = {
    normal: [{ frequenz: 300, dauer: 0.12 }],
    tischchat: [{ frequenz: 920, dauer: 0.10 }],
    aufdecktick: [{ frequenz: 840, dauer: 0.045 }],
    aufdeckwarnung: [{ frequenz: 380, dauer: 0.10 }, { frequenz: 250, dauer: 0.18 }],
    gewinnerPack: [{ frequenz: 650, dauer: 0.20 }],
    token: [{ frequenz: 420, dauer: 0.10 }],
karte: [{ frequenz: 700, dauer: 0.045 }],
    vierPacks: [
      { frequenz: 523, dauer: 0.25 },
      { frequenz: 659, dauer: 0.25 },
      { frequenz: 784, dauer: 0.45 },
    ],

    vierling: [
      { frequenz: 784, dauer: 0.25 },
      { frequenz: 988, dauer: 0.25 },
      { frequenz: 1175, dauer: 0.45 },
    ],

    eroeffnung: [
      { frequenz: 523, dauer: 0.40 },
      { frequenz: 659, dauer: 0.40 },
      { frequenz: 784, dauer: 0.50 },
      { frequenz: 659, dauer: 0.35 },
      { frequenz: 784, dauer: 0.45 },
      { frequenz: 988, dauer: 0.55 },
      { frequenz: 1047, dauer: 0.80 },
    ],
  }

  let zeit = audio.currentTime

  ;(toene[art] || []).forEach((ton) => {
    const oscillator = audio.createOscillator()
    const lautstaerke = audio.createGain()

    oscillator.frequency.value = ton.frequenz
    oscillator.connect(lautstaerke)
    lautstaerke.connect(audio.destination)

    lautstaerke.gain.setValueAtTime(0.15, zeit)
    lautstaerke.gain.exponentialRampToValueAtTime(
      0.001,
      zeit + ton.dauer,
    )

    oscillator.start(zeit)
    oscillator.stop(zeit + ton.dauer)

    zeit += ton.dauer + 0.06
  })

  if (!vorhandenerKontext) setTimeout(() => audio.close(), 5000)
}
  async function naechsteAufdeckung() {
    if (phase !== 'runde' || !kannAufdecken) return
    if (await spielAktion('aufdecken') && !training) {
      spieleCharwaliTon(aufdeckPosition === 3 ? 'gewinnerPack' : 'normal')
      if (aufdeckPosition === 3) spieleCharwaliTon('token')
    }
  }

  async function eigenesFotoSpeichern(foto) {
    if (!benutzerId || profil?.id !== benutzerId || fotoSperre.current || laufendeAktion.current) throw new Error('Das Profil ist noch nicht bereit.')
    fotoSperre.current = true
    setFotoSpeichert(true)
    try {
      const { error } = await supabase.rpc('charwali_profilfoto_speichern', { p_foto: foto })
      if (error) throw new Error('Profilbild konnte nicht gespeichert werden. Bitte erneut versuchen.')
      profilAbruf.current += 1
      setProfil((bisher) => bisher?.id === benutzerId ? { ...bisher, profilfoto: foto } : bisher)
    } finally {
      fotoSperre.current = false
      setFotoSpeichert(false)
    }
  }

  if (benutzerId && profilSchritt && !tischGewählt && !gewählterTisch && !training) {
    return <main className="charwali">
      <header className="kopf"><h1>CHARWALI</h1></header>
      <section className="anmeldung">
        <h2>Spieler-Anmeldung erfolgreich</h2>
        <p><Spielername>{registrierterSpielername}</Spielername>{profil?.land_code && <> <Landesflagge code={profil.land_code} /></>}</p>
        <Profilbild foto={eigenesProfilfoto} eigenes />
        <Bildauswahl foto={eigenesProfilfoto} gesperrt={profil?.id !== benutzerId || fotoSpeichert || beschaeftigt} speichern={eigenesFotoSpeichern} />
        {hatSitz === false && profil?.id === benutzerId && (
          profilEntwurf ? (
            <form className="spielerprofil" aria-label="Profil bearbeiten" onSubmit={profilSpeichern}>
              <label>
                Spielername
                <input autoFocus required dir="auto" className="spielername-eingabe" value={profilEntwurf.spieler_name}
                  onChange={(event) => setProfilEntwurf({ ...profilEntwurf, spieler_name: event.target.value })} />
              </label>
              <label>
                Land und Flagge
                <select value={profilEntwurf.land_code ?? ''}
                  onChange={(event) => setProfilEntwurf({ ...profilEntwurf, land_code: event.target.value })}>
                  <option value="">Keine Angabe</option>
                  {laender.map(({ code, name }) => (
                    <option key={code} value={code}>{name}</option>
                  ))}
                </select>
                <Landesflagge code={profilEntwurf.land_code} />
              </label>
              {profilFehler && <p role="alert">{profilFehler}</p>}
              <div className="spielerprofil-aktionen">
                <button type="submit" disabled={beschaeftigt || fotoSpeichert}>Speichern</button>
                <button type="button" disabled={beschaeftigt || fotoSpeichert} onClick={() => setProfilEntwurf(null)}>Abbrechen</button>
              </div>
            </form>
          ) : (
            <button type="button" disabled={beschaeftigt || fotoSpeichert} onClick={() => {
              setProfilFehler('')
              setProfilEntwurf({ ...profil, spieler_name: anzeigename(profil.spieler_name, '') })
            }}>Profil bearbeiten</button>
          )
        )}
        {authMeldung && <p role="status">{authMeldung}</p>}
        <button type="button" disabled={fotoSpeichert || beschaeftigt || Boolean(profilEntwurf)} onClick={() => {
          profilNachLogin.current = null
          setProfilSchritt(false)
        }}>Weiter zur Lobby</button>
        <button type="button" disabled={fotoSpeichert || beschaeftigt} onClick={abmelden}>Abmelden</button>
      </section>
    </main>
  }

  return (
    <main className={benutzerId && !gewählterTisch && !tischId && !training ? "charwali kompakt" : "charwali"}>
      {benutzerId && !tischGewählt && !gewählterTisch && !training ? (
        <div className="portrait">
          <Profilbild foto={eigenesProfilfoto} eigenes />
          <div className="portrait-name"><Spielername>{registrierterSpielername}</Spielername>{profil?.land_code && <span className="portrait-land"><Landesflagge code={profil.land_code} />{profil.land_code.toUpperCase()}</span>}</div>
          <button type="button" onClick={abmelden} disabled={beschaeftigt}>Abmelden</button>
        </div>
      ) : <header className="kopf">
        {!tischGewählt ? <div className="markenlogo">
          <img src="/logo-192.png" width="192" height="192" alt="" />
        </div> : <div className="deko-linie">
          <span>♠</span>
          <span>♥</span>
          <span>♣</span>
          <span>♦</span>
        </div>}
        <h1>CHARWALI</h1>
        {!tischGewählt && <Installation />}
     </header>}
     {benutzerId && <OnlineAnzeige key={benutzerId} sichtbar={!tischGewählt && !gewählterTisch} />}
     {benutzerId && <LobbyMusik key={benutzerId} benutzerId={benutzerId}
       sichtbar={!tischGewählt} videoLaeuft={videoLaeuft} />}

{!tischGewählt && (
  <>
    {!benutzer && (
      <section className="anmeldung">
        <h2>{registrierungOffen ? 'Spielerkonto registrieren' : 'Spieler-Anmeldung'}</h2>
        {!registrierungOffen && !hilfe.anderes && letzterSpieler && (hilfe.bekannt || !hilfe.adresse) && (
          <p className="letztes-profil">Zuletzt angemeldet als: <Spielername>{letzterSpieler.name}</Spielername></p>
        )}


        <form ref={hilfe.formular} className="zugang-form"
          key={registrierungOffen ? 'registrieren' : hilfe.anderes ? 'wechsel' : 'anmelden'}
          onSubmit={registrierungOffen
            ? registrieren
            : (event) => { void anmelden(event).finally(hilfe.korrigieren) }}>
          {registrierungOffen && <label htmlFor="zugang-name">Spielername</label>}
          <input id="zugang-name" type="text" name="spielername" placeholder="Spielername" aria-label="Spielername"
            className="spielername-eingabe" dir="auto" required hidden={hilfe.bekannt}
            autoComplete="off" value={hilfe.bekannt ? letzterSpieler.name : anmeldeName}
            onChange={(event) => { bestaetigungenZuruecksetzen(); setAnmeldeName(event.target.value) }} />
          {registrierungOffen && <label htmlFor="zugang-mail">E-Mail</label>}
          <input id="zugang-mail" type="email" name="email" placeholder="E-Mail" aria-label="E-Mail"
            autoComplete="username" required
            className={hilfe.kompakt ? 'zugang-verdeckt' : undefined}
            tabIndex={hilfe.kompakt ? -1 : undefined}
            defaultValue={registrierungOffen || hilfe.anderes ? '' : letzterSpieler?.email || ''}
            onChange={registrierungOffen ? bestaetigungenZuruecksetzen : undefined} />
          {registrierungOffen && <label htmlFor="zugang-passwort">Passwort</label>}
          <div className={hilfe.kompakt ? 'zugang-verdeckt' : undefined} inert={hilfe.kompakt}>
            <Passwortfeld id="zugang-passwort" name="password" placeholder="Passwort" aria-label="Passwort"
              aria-describedby={registrierungOffen ? 'passwort-hinweis' : undefined}
              autoComplete={registrierungOffen ? 'new-password' : 'current-password'} required />
          </div>
          {registrierungOffen && <small id="passwort-hinweis">Mindestens {mindestlaenge} Zeichen, maximal 72 UTF-8-Bytes.</small>}
          {!registrierungOffen && !hilfe.bekannt && <label className="merk-option">
            <input type="checkbox" checked={hilfe.merken} onChange={event => hilfe.setMerken(event.target.checked)} />
            E-Mail auf diesem Gerät merken
          </label>}

          {registrierungOffen && <label className="recht-bestaetigung">
            <input type="checkbox" checked={volljaehrig} onChange={(event) => setVolljaehrig(event.target.checked)} />
            <span>Ich bestätige, dass ich mindestens 18 Jahre alt bin.</span>
          </label>}
          {registrierungOffen && (
            <label className="recht-bestaetigung">
              <input type="checkbox" checked={bedingungenAkzeptiert} onChange={(event) => setBedingungenAkzeptiert(event.target.checked)} />
              <span>Ich akzeptiere die <a href={rechtslink('nutzungsbedingungen')} target="_blank" rel="noopener noreferrer">Nutzungsbedingungen</a> (Version {nutzungsbedingungenVersion}).</span>
            </label>
          )}
          <button type="submit" disabled={authLaden || (registrierungOffen && (!volljaehrig || !bedingungenAkzeptiert))}>
            {registrierungOffen ? 'Registrieren' : 'Anmelden'}
          </button>
        </form>
        {!registrierungOffen && !hilfe.bekannt && <div className="konto-kontakt"><KontoKontakt /></div>}
        {!registrierungOffen && !hilfe.kompakt && <PasswortVergessen key={String(hilfe.anderes)} anmeldeEmail={hilfe.adresse} />}
        {hilfe.bekannt ? <button className="konto-wechsel" type="button" disabled={authLaden} onClick={() => {
          merkWunsch.current = null
          hilfe.wechseln()
          setAnmeldeName('')
          setAuthMeldung('')
        }}>Anderes Konto verwenden</button> :
        <button type="button" className={registrierungOffen ? 'konto-wechsel' : undefined}
          disabled={authLaden} onClick={() => {
          setAnmeldeName(registrierungOffen && !hilfe.anderes ? letzterSpieler?.name ?? '' : '')
          setRegistrierungOffen(!registrierungOffen)
          bestaetigungenZuruecksetzen()
          setAuthMeldung('')
        }}>{registrierungOffen ? 'Zur Anmeldung' : 'Konto erstellen'}</button>}
        {authMeldung && <p role="status">{authMeldung}</p>}
        <RechtLinks bezeichnung="Rechtliche Informationen zur Anmeldung" />

      </section>
    )}

    <section className="spielehalle" hidden={!benutzerId}>
      <h2 className="gold-ueberschrift">CHARWALI SPIELEHALLE</h2>
      
      {benutzer && authMeldung && <p role="status">{authMeldung}</p>}
      {benutzerId && ungueltigerEinladungscode && <p role="status">Der Einladungscode ist ungültig.</p>}
      {meldung && <p role="status">{meldung}</p>}

      {benutzer && gewählterTisch && (
  <>
    <div style={{ textAlign: 'center', fontWeight: 'bold', margin: '10px 0' }}>
      {registrierterSpielername && <>Angemeldet als: <Spielername>{registrierterSpielername}</Spielername></>}
      {profil?.id === benutzerId && profil.land_code && (
        <div><Landesflagge code={profil.land_code} /></div>
      )}
    </div>

    {!gewählterTisch && hatSitz === false && !profilEntwurf && konto && <>
      <button className="konto-deaktivieren" type="button" disabled={beschaeftigt || konto.wartet} onClick={konto.deaktivieren}>Konto deaktivieren</button>
      {konto.fehler && <p role="alert">{konto.fehler} <button type="button" onClick={konto.aktualisieren}>Kontostatus aktualisieren</button></p>}
    </>}
    <div className="konto-kontakt"><KontoKontakt /></div>
    <div className="lobby-profilfoto" style={{ textAlign: 'center', margin: '15px 0' }}>
      <Profilbild key={eigenesProfilfoto} foto={eigenesProfilfoto} eigenes />
    </div>
    <button
  type="button"
  onClick={abmelden}
  disabled={beschaeftigt}
  style={{ display: 'block', margin: '10px auto' }}
>
  Abmelden
</button>
  </>
)}
      {!gewählterTisch ? (
  <>
    <div className="auswahl"><strong><Icon id="tables"/>{en?'Tables':'Tischauswahl'}</strong><b>{token ?? '–'} Token</b></div>
    <div className="lobby-einsatzgruppen">
      {tischEinsaetze.map((einsatz) => (
        <section className="lobby-einsatzgruppe" key={einsatz} aria-labelledby={`einsatz-${einsatz}`}>
          <h4 id={`einsatz-${einsatz}`}>{einsatz} Token</h4>
          {tische?.filter((tisch) => tisch.einsatz === einsatz).map((tisch) => {
            const kennung = tischKennung(einsatz, tisch.gruppenplatz, tisch.tisch_nummer)
            const { wartung, besetzt, reserviert, ersatz_gesucht: ersatzGesucht } = tisch
            const anzahl = Math.min(4, besetzt + reserviert)
            const freiGesperrt = anzahl === 0 && !tisch.vollstaendig_frei
            return (
              <div className={"lobby-tischzeile" + (ersatzGesucht ? " ersatz-gesucht" : "")} key={tisch.id}>
                <button
                  type="button"
                  disabled={!benutzerId || beschaeftigt || wartung || Boolean(profilEntwurf)}
                  aria-describedby={`tischbelegung-${tisch.tisch_nummer}`}
                  onClick={() => {
                    if (wartung) return
                    spielBetreten(tischAuswahl(tisch))
                  }}
                >
                  Tisch {kennung}
                  {wartung && <><br />{wartungsmeldung}</>}
                </button>
                <span id={`tischbelegung-${tisch.tisch_nummer}`}
                  className={`tischbelegung ${freiGesperrt ? '' : belegungsFarbe[anzahl] ?? ''}`}>
                  {reserviert > 0 ? `${besetzt} besetzt, ${reserviert} reserviert` : freiGesperrt ? 'Gesperrt' : belegungsText[anzahl] ?? '–'}
                </span>
                 {tisch.suche_bis && !wartung && (
                  <div className="ersatzaufruf">
                    <strong>Ersatz gesucht · 30 Sekunden Vorrang</strong>
                    <span>Laufende Hand übernehmen, ohne den Einsatz erneut zu zahlen. Nächste Hand regulär.</span>
                    <button type="button" disabled={!benutzerId || beschaeftigt || hatSitz || Boolean(profilEntwurf)}
                      onClick={() => ersatzUebernehmen(tisch)}>Platz übernehmen</button>
                  </div>
                )}
                {!tisch.suche_bis && tisch.computerplaetze > 0 && !wartung && (
                  <span>{tisch.computerplaetze} Computer – nach Spielende übernehmbar</span>
                )}
                {(ersatzGesucht > 0 || tisch.vorgemerkt) && !wartung && (
                  <div className="ersatzaufruf">
                    {tisch.vorgemerkt ? (
                      <strong role="status">Für einen freien Platz vorgemerkt. Der Tisch öffnet sich bei Zuteilung automatisch.</strong>
                    ) : (
                      <>
                        <strong>Ersatzspieler gesucht – {ersatzGesucht} {ersatzGesucht === 1 ? 'Platz' : 'Plätze'}</strong>
                        <button type="button" disabled={beschaeftigt || hatSitz === true}
                          onClick={() => tischAktion(async () => {
                            const { data, error } = await supabase.rpc('charwali_ersatz_melden', { p_tisch_id: tisch.id })
                            if (error || data?.erfolg !== true || !data.meldung_nr) {
                              setMeldung('Ersatzmeldung konnte nicht bestätigt werden. ' + (error?.message ?? 'Bitte versuche es erneut.'))
                              return
                            }
                            setTische((alt) => alt.map((eintrag) =>
                              eintrag.id === tisch.id ? { ...eintrag, vorgemerkt: true } : eintrag))
                            setMeldung('')
                          })}>
                          Für freien Platz melden
                        </button>
                      </>
                    )}
                  </div>
                )}
              </div>
            )
          })}
        </section>
      ))}
    </div>
    {benutzerId && !profilEntwurf && <TrainingAuswahl rest={trainingsstand?.rest}
      beschaeftigt={beschaeftigt} fehler={trainingFehler}
      starten={(anzahl) => trainingOeffnen('erstellen', null, anzahl)}
      beitreten={(code) => trainingOeffnen('beitreten', code, null)} />}
    <LobbyExtras key={benutzerId} benutzerId={benutzerId} videoWiedergabe={setVideoLaeuft}
      guthabenAktualisieren={() => setGuthabenVersion((version) => version + 1)}>
    {benutzerId && <EinladungEingeben oeffnen={(code) => {
      setMeldung('')
      setEinladungscode(code)
    }} />}

    </LobbyExtras>
<footer><RechtLinks bezeichnung="Rechtliche Informationen in der Spielehalle" /></footer>
  </>
) : (
  <div className="lobby-tisch">
    <h2>DEINE CHARWALI LOBBY</h2>

    {registrierterSpielername && <p>Willkommen, <Spielername>{registrierterSpielername}</Spielername></p>}

    <h3>
      Tisch {gewaehlteKennung}
    </h3>

    <p>
      Einsatz: {gewählterTisch.einsatz} Token
    </p>

    {einladungsTisch && gewählterTisch.einladung && (
      <p>{einladungsTisch.reserviert} Plätze über diese Einladung verfügbar</p>
    )}
    <p>Dein Guthaben: {token ?? '–'} Token</p>
<div className="online-sitzplaetze">
  <h3>Spieler am Tisch</h3>

  {onlineSitzplaetze.map((platz) => (
  <div className="online-sitzplatz" key={platz.platz_nummer}>
    <span>Platz {platz.platz_nummer}</span>

    <strong>
      {platz.spieler_id && !(platz.computer && platz.spieler_name === 'Ersatz gesucht') && <Profilbild klein computer={platz.computer === true} foto={platz.spieler_id === benutzerId ? eigenesProfilfoto : platz.profilfoto} />}
      <Spielername>{platz.spieler_name || 'Noch frei'}</Spielername>{' '}<Landesflagge code={platz.land_code} />
    </strong>

    <span>
      {platz.computer && platz.spieler_name === 'Ersatz gesucht' ? '⏳ 30 Sekunden Vorrang' : platz.computer ? 'Computerspieler' : platz.spieler_id ? '🟢 Besetzt' : '⚪ Frei'}
    </span>

  </div>
))}</div>
    {gewählterTisch.einladung && <button type="button" disabled={beschaeftigt}
      onClick={() => spielBetreten(gewählterTisch)}>Einladung annehmen</button>}
<button
  type="button"
  disabled={beschaeftigt}
  onClick={anderenTischWaehlen}
>
  Anderen Tisch wählen
</button>
<button
  type="button"
  disabled={tischGewählt}
  onClick={abmelden}
>
  Abmelden
</button>
  </div>
)}
    </section>
  </>
)}
{tischGewählt && (
  <>
    {tischId && suchtErsatz && <>
      <p role="status">{status.suchPause ? `Ersatzsuche pausiert · ${Math.ceil(status.suchRest)} s übrig`
        : 'Ersatz gesucht · Bis zu 30 Sekunden Vorrang für Menschen.'}</p>
      {ersterMensch?.spieler_id === benutzerId && (status.suchPause || !status.suchPauseGenutzt) && <button type="button" disabled={beschaeftigt}
        onClick={() => spielAktion(status.suchPause ? 'suche_fortsetzen' : 'suche_pause')}>
        {status.suchPause ? 'Fortsetzen' : 'Wartezeit pausieren'}
      </button>}
    </>}
    {!training && eigenerSitz >= 0 && (
      <Tischeinladung key={tischId} tisch={{ ...gewählterTisch, kennung: gewaehlteKennung }}
        gesperrt={phase !== 'bereit' || sitze.every((platz) => platz.spieler_id)}
        freiePlaetze={Math.max(0, sitze.filter((platz) => !platz.spieler_id).length - tischReserviert)} />
    )}
    {training && (
      <section className="training-warteraum">
        <h2>Computerspiel – Training</h2>
        <Trainingslimit rest={trainingsstand.rest} />
        {trainingsstand.menschen === 1 && <Spielabbruch key={trainingsraum}
          abbrechen={einzeltrainingAbbrechen} beschaeftigt={beschaeftigt} />}
        {phase === 'trainingWarten' && (
          <>
            <p>{sitze.filter((sitz) => !sitz.computer).length} von {trainingsstand.menschen} echten Spielern verbunden</p>
            <label>Einladungscode <input readOnly value={trainingsraum} onFocus={(event) => event.target.select()} /></label>
            <p>Teile den Code mit deinen Mitspielern. Sobald alle da sind, beginnt das Training.</p>
            <button type="button" disabled={beschaeftigt} onClick={neuesSpiel}>Neues Spiel – Lobby</button>
          </>
        )}
        {trainingFehler && !meldung && <p role="alert">{trainingFehler}</p>}
        {phase !== 'trainingWarten' && kartenton.current?.audio.state !== 'running' && (
          <button type="button" onClick={kartentonAktivieren}>Kartenton aktivieren</button>
        )}
      </section>
    )}
    <div className="steuerung"> 
 <div className="aktionsleiste">
  {spielAbgeschlossen && !zeigtLetztePacks && (
  <>
    <button
      type="button"
      disabled={beschaeftigt || !kannWeiterspielen || !einsatzVerfuegbar}
      onClick={weiterSpielen}
    >
      {weiterIds.includes(benutzerId) ? 'Zugestimmt' : 'Weiter spielen'}
    </button>

    <button
      type="button"
      disabled={beschaeftigt || rueckmeldungOffen}
      onClick={neuesSpiel}
    >
      Neues Spiel – Lobby
    </button>
  </>
)}
{!training && handId && !spielAbgeschlossen && eigenerSitz >= 0 && (
  (menschenAmTisch.length === 1
    ? <span>Als letzter Mensch kannst du nach dieser Hand den Tisch verlassen.</span>
    : <button type="button" disabled={beschaeftigt} onClick={neuesSpiel}>Tisch verlassen</button>)
)}
{!training && !suchtErsatz && phase === 'bereit' && eigenerSitz >= 0 && !handId && <>
  <button type="button" disabled={beschaeftigt} onClick={neuesSpiel}>Tisch verlassen</button>
  {menschenAmTisch.length < 4 && (startPausiert || status.startBis) && (
    <strong role="timer" dir="ltr" style={{display:'inline-flex',alignItems:'center',gap:6,fontVariantNumeric:'tabular-nums',whiteSpace:'nowrap'}}>
      {startPausiert ? '⏸' : '⏳'} {startPausiert ? Math.ceil(status.startRest) : bleibt(status.startBis)} s
      <progress aria-label="Wartezeit" max={30} value={startPausiert ? Math.ceil(status.startRest) : bleibt(status.startBis)} style={{width:'min(20vw,90px)',accentColor:'#ffc94b'}} />
    </strong>
  )}
  {ersterMensch?.spieler_id === benutzerId && menschenAmTisch.length < 4 &&
    (startPausiert || (!status.startPauseGenutzt && bleibt(status.startBis) > 0)) && (
      <button type="button" disabled={beschaeftigt}
        onClick={() => spielAktion(startPausiert ? 'start_fortsetzen' : 'start_pause')}>
        {startPausiert ? 'Fortsetzen' : 'Wartezeit pausieren'}
      </button>
    )}
  {!sitze[eigenerSitz].bereit && <button type="button" disabled={beschaeftigt || !einsatzVerfuegbar}
    onClick={() => spielAktion('weiterspielen')}>Weiter spielen</button>}
</>}
  {phase === 'runde' && (
    <button
      type="button"
      className="aufdecken-button"
      disabled={beschaeftigt || !kannAufdecken}
      onClick={naechsteAufdeckung}
    >
      {aufdeckPosition === 0
        ? 'Erste Karte aufdecken'
        : 'Nächste Karte aufdecken'}
    </button>
  )}

  
</div>
</div>
      <section className="statusbereich" aria-live="polite">
        
        {ergebnisRunde != null && letzterGewinner && (
          <p><strong>{ergebnisRunde}. Runde – <Spielername>{nameFuer(letzterGewinner)}</Spielername> gewinnt {nettogewinn} Token</strong></p>
        )}
        {zeigtSpielgebuehr && <p>Spielgebühr: {status.gebuehrProzent} %</p>}
        {zuWenigToken && (spielAbgeschlossen || phase === 'bereit') && (
          <p>Dein Guthaben reicht für den Einsatz von {gewählterTisch.einsatz} Token nicht aus.</p>
        )}
        {phase === 'runde' && !rundenPause && naechsterAufdecker && (
          <p>{runde + 1}. Runde – <Spielername>{nameFuer(naechsterAufdecker)}</Spielername> deckt auf.</p>
        )}
        {spielAbgeschlossen && !zeigtLetztePacks && letzterGewinner && (
          <p>{training
            ? sitze.some((platz) => !platz.bereit)
              ? 'Ein Spieler ist in die Lobby zurückgekehrt.'
              : `${weiterIds.length} von ${trainingsstand.menschen} echten Spielern haben zugestimmt.`
            : gemischterTisch
              ? `${menschenAmTisch.filter((platz) => weiterIds.includes(platz.spieler_id)).length} von ${menschenAmTisch.length} menschlichen Spielern haben zugestimmt.`
              : `${andereStimmen} von 3 Spielern haben zugestimmt. Danach bestätigt der Kartengeber.`}</p>
        )}
        {rueckmeldungOffen && Object.entries(rueckmeldungen).map(([id, frist]) => (
          <div className="rueckmeldung" key={id}>
            <Spielername>{nameFuer(id)}</Spielername>{' '}
            <span role="timer" aria-label={'Rückmeldefrist für ' + nameFuer(id)}>{bleibt(frist)} s Rückmeldefrist</span>
            {id === benutzerId && <button type="button" disabled={beschaeftigt || bleibt(frist) === 0}
              onClick={() => spielAktion('anwesenheit_bestaetigen', { handId })}>Anwesenheit bestätigen</button>}
          </div>
        ))}
        {!training && phase === 'runde' && kartenton.current?.audio.state !== 'running' && (
          <button type="button" onClick={kartentonAktivieren}>Aufdecktöne aktivieren</button>
        )}
        {meldung && <p>{meldung}</p>}

        
          
        
        {vierlingRang != null && phase === 'vierling' && (
          <p>
            <strong>Vierling:</strong> vier {werte.find((wert) => wert.rang === vierlingRang)?.name}
          </p>
        )}

        
      </section>
{(phase === 'gezogen' ||
  phase === 'neuerGeber' ||
  (phase === 'bereit' && handId && gleichstandSpieler.length > 0)) && (
        <section className="ziehbereich">
          {ziehungen.length > 0 && <h2 className="gold-ueberschrift">Gezogene Karten</h2>}
          {ziehungen.length > 0 && (
            <p className="erklaerung">Die höchste Karte bestimmt den Kartengeber.</p>
          )}

          <div className="ziehkarten">
            {ziehungen.map((eintrag) => (
              <div className="ziehkarte" key={eintrag.spielerId}>
                <Spielkarte karte={eintrag.karte} />
                <strong><Spielername>{nameFuer(eintrag.spielerId)}</Spielername></strong>

                {eintrag.spielerId === onlineSpiel?.kartengeber_id && (
                  <span className="gewinner-markierung">
                    Kartengeber
                  </span>
                )}
              </div>
            ))}
          </div>
        </section>
      )}
    {phase !== 'trainingWarten' && <section className={`tisch neuer-tisch ${phase === 'packs' ? 'pack-phase' : ''} ${animationLaeuft ? 'verteil-phase' : ''}`}>
        <div className="tisch-mitte">
  <div className="ornament">✦</div>
  <h2>CHARWALI</h2>
{geberAnzeigeId && (
  <div className="kartengeber-anzeige">
    🃏 {spielAbgeschlossen ? 'Nächster Kartengeber' : 'Kartengeber'}: <strong><Spielername>{nameFuer(geberAnzeigeId)}</Spielername></strong>
  </div>
)} {!training && !regulaeresSpielende && <div className={`gemeinsamer-topf ${topf > 0 ? 'topf-aktiv' : ''}`}>
  <span>🪙 GEMEINSAMER TOPF</span>

  <strong>{onlineSpiel ? `${topf} Token` : '–'}</strong>
</div>}

          <p>
            {phase === 'bereit' && <span role="status">{handId ? 'Kartengeber wird ermittelt …'
              : startPausiert ? `Wartezeit pausiert · ${Math.ceil(status.startRest)} s übrig · Bei 4 Menschen startet das Spiel sofort.`
              : status.startBis && bleibt(status.startBis) > 0
                ? `${menschenAmTisch.length} von 4 Menschen · Start in ${bleibt(status.startBis)} s`
                : sitze.some(p => p.spieler_id && !p.bereit) ? 'Warte auf Zustimmung' : 'Warte auf Spielstart …'}</span>}
            {phase === 'gezogen' && 'Der Kartengeber steht fest'}
            {animationLaeuft && <><Spielername>{kartengeber}</Spielername> verteilt die Karten.</>}
            {phase === 'verteilen' && !animationLaeuft && (eigenePacksFertig
              ? `Packs gespeichert. ${fertigIds.length} von 4 Spielern sind fertig.`
              : 'Deine Karten werden geladen')}
            {phase === 'sortieren' && 'Deine Karten werden vorbereitet'}
            {phase === 'packs' && 'Sortiere deine Karten'}
            {phase === 'vierling' && !training && 'Vierling gewinnt den Topf'}
          </p>
{phase === 'packs' && Number.isFinite(sortierFrist) && sortierZeit !== null && (
  <div
    className={`sortier-countdown ${
      sortierZeit <= 10
        ? 'zeit-rot'
        : sortierZeit <= 30
          ? 'zeit-gelb'
          : 'zeit-gruen'
    }`}
  >
    ⏱️ Sortierzeit:
    <strong>{sortierZeit}</strong>
    Sekunden
    {sortierZeit === 0 && <span>Deine Packs werden automatisch vervollständigt.</span>}
  </div>
)}          <div className="kartenfarben">♠ ♥ ♦ ♣</div>
        </div>
        {spielerNamen.map((name, index) => (
          <div
            className={`spieler ${
              index === 0
                ? 'rechts'
                : index === 1
                  ? 'oben'
                  : index === 2
                    ? 'links'
                    : 'unten'
            }`}
           key={index}
>
  {benutzerId && sichtbareSitze[index]?.spieler_id === benutzerId
    ? <Profilbild foto={eigenesProfilfoto} eigenes />
    : <Profilbild foto={spielerFotos[index]} computer={sichtbareSitze[index]?.computer === true} />}

   <h3 className={
  (markierterSpieler && markierterSpieler === sichtbareSitze[index]?.spieler_id) ||
  (geberAnzeigeId && geberAnzeigeId === sichtbareSitze[index]?.spieler_id)
    ? 'spieler-titel-aktiv'
    : ''
}>
  {geberAnzeigeId && geberAnzeigeId === sichtbareSitze[index]?.spieler_id ? '🃏 ' : ''}
  {markierterSpieler && markierterSpieler === sichtbareSitze[index]?.spieler_id
    ? '🏆 '
    : ''}
  <Spielername>{name}</Spielername>
  {!training && chat.reaktionen[sichtbareSitze[index]?.spieler_id] &&
    <span className="tisch-smiley">{chat.reaktionen[sichtbareSitze[index].spieler_id]}</span>}
  {!training && <Verwarnungen anzahl={status.verwarnungen?.[sichtbareSitze[index]?.spieler_id]} />}
  <Landesflagge code={sichtbareSitze[index]?.land_code} />
</h3>
{phase === 'runde' && aufdeckSekunden > 0 && naechsterAufdecker === sichtbareSitze[index]?.spieler_id &&
  <Aufdeckausschlag sekunden={aufdeckSekunden} />}
            
<div className="tokenstand">
  <strong>{sichtbareSitze[index]?.computer ? 'Computerspieler' : <>Token: {index === 3 ? token ?? '–' : status.guthaben?.[sichtbareSitze[index]?.spieler_id] ?? '–'}</>}</strong>
  
</div>
<p className="einsatzanzeige">

</p>
            {animationLaeuft && geberSitz >= 0 ? (
              <div className="verteil-stapel" aria-label="Ausgeteilte Karten">
                {verteilStatus === 'laeuft' && Array.from({ length: deckGroesse / 4 }, (_, nummer) => (
                  <div
                    className="verteil-karte"
                    key={nummer}
                    onAnimationEnd={index === geberSitz && nummer === deckGroesse / 4 - 1
                      ? () => setVerteilung({ handId, status: 'fertig' })
                      : undefined}
                    style={{
                      '--karte-index': nummer,
                      '--karten-intervall': `${kartenIntervall}ms`,
                      animationDelay: `${(nummer * 4 + (index - geberSitz + 3) % 4) * kartenIntervall}ms`,
                    }}
                  >
                    <Spielkarte verdeckt />
                  </div>
                ))}
              </div>
            ) : phase === 'runde' || phase === 'vierling' || zeigtLetztePacks ? (
              aktuelleAufdeckungen.some(
                (eintrag) => eintrag.spielerId === sichtbareSitze[index]?.spieler_id,
              ) ? (
                <Spielpack
                  gewonnen={sichtbarerPackGewinner === sichtbareSitze[index]?.spieler_id}
                  karten={
                    aktuelleAufdeckungen.find(
                      (eintrag) => eintrag.spielerId === sichtbareSitze[index]?.spieler_id,
                    )?.karten || []
                  }
                />
              ) : (
                <Spielpack karten={verdeckteKarten} verdeckt />
              )
            ) : phase === 'packs' && index === 3 ? (
              <div
                className="karten hand-zum-sortieren eigene-hand"
                onDragOver={(event) => event.preventDefault()}
                onDrop={handleDropZurHand}
              >
                {!vierlingRestAbgelegt && sortierteHand.map((karte) => (
                  <Spielkarte
                    key={karte.id}
                    karte={karte}
                    draggable
                    ausgewaehlt={gezogeneKarteId === karte.id}
                    onClick={() => {
                      const vierling = packs[0].length === 3 &&
                        packs[0].every((k) => k.rang === karte.rang)
                      const ziel = vierling ? 0 : packs.findIndex((pack) => pack.length < 3)
                      if (ziel >= 0) kartePackHinzufuegen(karte, ziel)
                    }}
                    onDragStart={(event) => {
                      event.dataTransfer.setData('text/plain', karte.id)
                      event.dataTransfer.effectAllowed = 'move'
                      handleDragStart(karte, 'hand')
                    }}
                    onDragEnd={() => setGezogeneKarteId(null)}
                  />
                ))}
              </div>
            ) : null}

            {phase === 'runde' && (
              <span className="kartenanzahl">
                {aktuelleAufdeckungen.some(
                  (eintrag) => eintrag.spielerId === sichtbareSitze[index]?.spieler_id,
                )
                  ? 'Aufgedeckt'
                  : 'Verdeckt'}
              </span>
            )}
          </div>
        ))}
        {phase === 'packs' && (
          <div className="sortier-auf-dem-tisch">
            <h3>Deine vier Packs</h3>

            <div className="packs-auswahl">
              {packs.slice(0, einzelnerVierling ? 1 : 4).map((pack, index) => {
                const maximaleKartenanzahl = index === 0 ? 4 : 3
  const packsVoll =
    (packs[0].length === 3 ||
      (packs[0].length === 4 && istVierling(packs[0]))) &&
    packs[1].length === 3 &&
    packs[2].length === 3 &&
    packs[3].length === 3

  const packFalsch =
    packsVoll &&
    index < 3 &&
    vergleichePacks(pack, packs[index + 1]) < 0
                return (
                  <div
                    className={`pack-feld ${
  pack.length === maximaleKartenanzahl ? 'pack-voll' : ''
} ${packFalsch ? 'pack-falsch' : ''}`}
                    key={index}
                    onDragOver={(event) => {
                      event.preventDefault()
                      event.dataTransfer.dropEffect = 'move'
                    }}
                    onDrop={(event) => handleDropInPack(event, index)}
                  >
                    <h4>Pack {index + 1}</h4>

                    <div className="karten pack-karten">
                      {pack.map((karte) => (
                        <Spielkarte
                          key={karte.id}
                          karte={karte}
                          draggable
                          ausgewaehlt={gezogeneKarteId === karte.id}
                          onClick={() => entferneAusPack(karte, index)}
                          onDragStart={(event) => {
                            event.dataTransfer.setData(
                              'text/plain',
                              karte.id,
                            )
                            event.dataTransfer.effectAllowed = 'move'
                            handleDragStart(karte, 'pack')
                          }}
                          onDragEnd={() => setGezogeneKarteId(null)}
                        />
                      ))}

                      {pack.length === 0 && (
                        <span className="pack-leer">
                          Karten hier ablegen
                        </span>
                      )}
                    </div>

                    <span className="pack-zaehler">
                      {pack.length} / {maximaleKartenanzahl} Karten
                    </span>
                  </div>
                )
              })}
            </div>

            <p>{vierlingRestAbgelegt ? '9 Restkarten abgelegt' : `Noch nicht einsortiert: ${sortierteHand.length} Karten`}</p>

            {ablegeKarte && (
              <p>
                Abgelegte Karte: {ablegeKarte.name}{' '}
                {kartenfarbe(ablegeKarte)}
              </p>
            )}

            {kannPacksAbgeben && (
              <button type="button" disabled={beschaeftigt} onClick={starteRunden}>Runden starten</button>
            )}
            {einzelnerVierling && !vierlingRestAbgelegt && (
              <button type="button" onClick={karteAblegen}>9 Restkarten ablegen</button>
            )}
            {normalePacksVoll && sortierteHand.length === 1 && (
              <button type="button" onClick={karteAblegen} disabled={!packsNachStaerke}>
                Letzte Karte ablegen
              </button>
            )}

          </div>
        )}
            </section>}
    {!training && eigenerSitz >= 0 && <Tischkommunikation key={`${benutzerId}:${tischId}:${sitze[eigenerSitz]?.eintrittsnummer}`}
      tischId={tischId} benutzerId={benutzerId} sitze={sitze} chat={chat} tonAktivieren={kartentonAktivieren} />}

  </>
)}

      <footer className="fusszeile">
        <span>♠</span> CHARWALI <span>♦</span>
      </footer>
    </main>
  )
}
