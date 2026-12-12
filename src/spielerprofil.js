// ISO 3166-1 alpha-2 sowie XK für Kosovo.
export const laendercodes =
  'AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC VE VG VI VN VU WF WS XK YE YT ZA ZM ZW'.split(' ')

const regionsnamen = new Intl.DisplayNames(['de'], { type: 'region' })

export const laender = laendercodes.map((code) => ({
  code,
  name: regionsnamen.of(code),
})).sort((a, b) => a.name.localeCompare(b.name, 'de'))

export function nameVorbereiten(eingabe) {
  return eingabe.replace(/^\p{White_Space}+|\p{White_Space}+$/gu, '').normalize('NFC')
}

export function namensfehler(name) {
  // Joiner und Variantenzeichen sind im Schriftkontext erlaubt, etwa in Dari oder Hindi.
  // Die Zeichenklasse benennt absichtlich einzelne Variantenzeichen.
  // eslint-disable-next-line no-misleading-character-class
  const varianten = /[\u180b-\u180d\u180f\ufe00-\ufe0f\u{e0100}-\u{e01ef}]/gu
  if (name.includes('@')) return 'Bitte wähle einen Spielernamen ohne @.'
  const sichtbar = name.replace(varianten, '')
  if (!/[\p{L}\p{N}\p{P}\p{S}]/u.test(sichtbar)) return 'Bitte einen sichtbaren Spielernamen eingeben.'
  if (/[\p{Cc}\p{Zl}\p{Zp}]/u.test(name) ||
      /\p{Default_Ignorable_Code_Point}/u.test(sichtbar.replace(/[\u200c\u200d]/gu, '')) ||
      /(^|\s|[\u200c\u200d])[\u200c\u200d]|[\u200c\u200d](?=\s|$)/u.test(sichtbar) ||
      // eslint-disable-next-line no-misleading-character-class
      /(^|\s)[\u180b-\u180d\u180f\ufe00-\ufe0f\u{e0100}-\u{e01ef}]/u.test(name)) {
    return 'Der Spielername enthält unzulässige unsichtbare Zeichen.'
  }
  return ''
}

export const nameVergeben = 'Dieser Spielername ist bereits vergeben. Bitte wähle einen anderen.'

export function anzeigename(wert, ersatz = 'Spieler') {
  const name = typeof wert === 'string' ? wert.trim() : ''
  return name && !name.includes('@') ? name : ersatz
}
