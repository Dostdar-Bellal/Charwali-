"""Erzeugt beide CHARWALI-Spots aus Originalgrafiken und synthetischer Musik."""
import argparse
import math
from pathlib import Path
import subprocess
import tempfile
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont

GOLD = '#f0ce84'
IVORY = '#fff5db'
MINT = '#b6e0cb'
FONTS = Path('/usr/share/fonts/truetype/dejavu')
SLOGAN = ('Dein Spiel.', 'Deine Strategie.', 'Dein Glück.')
TITEL = 'CHARWALI – ' + ' '.join(SLOGAN)

KURZ = [
    (3, 'CHARWALI', ('Vier am Tisch.',), 'karten'),
    (4, 'Jede Karte zählt.', ('Sortiere deine Hand.', 'Lies das Spiel.'), 'karten'),
    (4, 'Dein Platz wartet.', ('100 kostenlose Start-Token',), 'token'),
    (4, 'CHARWALI', SLOGAN, 'finale'),
]

INFO = [
    (5, 'CHARWALI', SLOGAN, 'finale'),
    (6, 'Konto erstellen', ('Registriere dich und wähle', 'deinen Spielernamen.'), 'konto'),
    (6, '100 Start-Token', ('Kostenlos für neue Spieler.',), 'token'),
    (6, 'Wähle deinen Tisch', ('5 · 10 · 20 · 50 · 100 Token Einsatz', 'Vier Plätze pro Tisch.'), 'tische'),
    (7, 'Spiele deine Karten', ('Sortiere 13 Karten in vier Packs.', 'Deckt eure Karten nacheinander auf.'), 'karten'),
    (5, 'Erst mal trainieren?', ('Übe im Trainingsmodus.',), 'training'),
    (6, 'Kostenloses Glücksrad', ('Alle 12 Stunden kostenlos drehen.',), 'rad'),
    (4, 'CHARWALI', SLOGAN, 'finale'),
]


def schrift(groesse, fett=False, serif=False):
    name = 'DejaVuSerif' if serif else 'DejaVuSans'
    return ImageFont.truetype(str(FONTS / (name + ('-Bold' if fett else '') + '.ttf')), groesse)


def zeichne_datei(ziel, breite, hoehe, titel, zeilen, motiv, index, gesamt):
    quer = breite > hoehe
    y, x = np.ogrid[:hoehe, :breite]
    licht = np.exp(-4 * (((x / breite) - (.69 if quer else .5)) ** 2 + ((y / hoehe) - .56) ** 2))
    basis = np.array([4, 17, 18]) + licht[..., None] * np.array([11, 58, 46])
    bild = Image.fromarray(basis.astype('uint8')).convert('RGBA')
    d = ImageDraw.Draw(bild)
    rand = 65 if quer else 58
    d.rounded_rectangle((rand, rand, breite-rand, hoehe-rand), radius=29, outline='#6b8060', width=2)
    d.text((rand + 43, rand + 40), 'CHARWALI', fill=GOLD, font=schrift(29, True))
    d.text((breite-rand-43, rand+42), '◆', fill=GOLD, font=schrift(28), anchor='ra')
    tx = 130 if quer else breite // 2
    ty = 433 if quer else 476
    align = 'la' if quer else 'ma'
    taille = 82 if quer else 88
    while d.textlength(titel, font=schrift(taille, True, True)) > (1125 if quer else 880):
        taille -= 2
    d.text((tx, ty), titel, fill=IVORY, font=schrift(taille, True, True), anchor=align)
    for nummer, zeile in enumerate(zeilen):
        d.text((tx, ty + taille + 42 + nummer * 59), zeile, fill=MINT, font=schrift(39), anchor=align)

    cx, cy = (1480, 545) if quer else (breite // 2, 1190)
    for radius in (199, 224, 250):
        d.ellipse((cx-radius, cy-radius, cx+radius, cy+radius), outline='#517a66', width=2)
    if motiv == 'rad':
        farben = ['#dcb45d', '#a16e51', '#28584b', '#a88d58', '#476754', '#865d46']
        for k, farbe in enumerate(farben):
            d.pieslice((cx-168, cy-168, cx+168, cy+168), k*60, (k+1)*60, fill=farbe, outline='#102a23', width=4)
        d.ellipse((cx-23, cy-23, cx+23, cy+23), fill=IVORY)
        d.polygon([(cx-22, cy-192), (cx+22, cy-192), (cx, cy-151)], fill=IVORY)
    elif motiv in ('karten', 'finale', 'training'):
        for off, winkel, rang, farbe in [(-120, 23, 'K ♣', '#143e34'), (0, 0, 'A ♠', '#143e34'), (115, -23, 'Q ♥', '#a03c32')]:
            karte = Image.new('RGBA', (136, 208))
            kd = ImageDraw.Draw(karte)
            kd.rounded_rectangle((1, 1, 134, 206), radius=16, fill=IVORY, outline=GOLD, width=4)
            kd.text((15, 13), rang, font=schrift(24, True), fill=farbe)
            kd.text((68, 109), rang[-1], font=schrift(64), fill=farbe, anchor='mm')
            karte = karte.rotate(winkel, resample=Image.Resampling.BICUBIC, expand=True)
            bild.alpha_composite(karte, (cx+off-karte.width//2, cy-karte.height//2))
    elif motiv == 'tische':
        d.rounded_rectangle((cx-155, cy-79, cx+155, cy+79), radius=74, fill='#1e5d47', outline=GOLD, width=5)
        for dx, dy in ((0,-130), (0,130), (-200,0), (200,0)):
            d.ellipse((cx+dx-20,cy+dy-20,cx+dx+20,cy+dy+20), fill=GOLD)
        d.text((cx, cy), '♠  ♥  ♦  ♣', font=schrift(41), fill=IVORY, anchor='mm')
    else:
        d.ellipse((cx-165, cy-165, cx+165, cy+165), fill='#16503f', outline=GOLD, width=5)
        d.ellipse((cx-142, cy-142, cx+142, cy+142), outline='#759673', width=2)
        d.text((cx, cy), '100' if motiv == 'token' else '+', font=schrift(110, True, True), fill=GOLD, anchor='mm')
    bar_y = hoehe - rand - 66
    for i in range(gesamt):
        px = rand + 43 + i * 44
        d.rounded_rectangle((px, bar_y, px + 31, bar_y + 5), radius=2, fill=GOLD if i == index else '#557264')
    bild.convert('RGB').save(ziel)


def tonspur(ziel, sekunden, kurz):
    sr = 48000
    beat = 60 / (128 if kurz else 104)
    rng = np.random.default_rng(433 if kurz else 149)
    audio = np.zeros(int(sr * sekunden))
    akkorde = [(57, 60, 64), (53, 57, 60), (60, 64, 67), (55, 59, 62)]

    def add(start, dauer, klang):
        anfang = round(start * sr)
        ende = min(anfang + round(dauer * sr), len(audio))
        if ende > anfang:
            t = np.arange(ende - anfang) / sr
            audio[anfang:ende] += klang(t) * np.minimum(1, t / .008)

    def sinus(hz, t):
        return np.sin(2 * np.pi * hz * t)

    for i in range(math.ceil(sekunden / beat)):
        zeit = i * beat
        dreiklang = akkorde[(i // 4) % len(akkorde)]
        grund = 440 * 2 ** ((dreiklang[0] - 81) / 12)
        if kurz or i % 2 == 0:
            add(zeit, .28, lambda t: .33 * np.sin(2 * np.pi * (47*t + 1.65*(1-np.exp(-35*t)))) * np.exp(-15*t))
        if i % 4 in (1, 3):
            add(zeit, .18, lambda t: .12 * rng.normal(size=len(t)) * np.exp(-28*t))
        for teil in (0, 1):
            add(zeit + teil * beat / 2, .08, lambda t: .034 * rng.normal(size=len(t)) * np.exp(-65*t))
        add(zeit + (beat / 2 if kurz else 0), beat * .67,
            lambda t: .13 * (sinus(grund, t) + .25 * sinus(grund * 2, t)) * np.exp(-3*t))
        for j in range(2):
            midi = dreiklang[(i + 2*j) % 3] + (12 if (i+j) % 4 != 0 else 0)
            hz = 440 * 2 ** ((midi - 69) / 12)
            if kurz:
                add(zeit + j * beat / 2, .25, lambda t: .095 * (sinus(hz,t) + .3*sinus(2*hz,t)) * np.exp(-11*t))
            else:
                def gezupft(t):
                    phase = 2*np.pi*hz*t + .5*np.exp(-11*t)*np.sin(2*np.pi*hz*t)
                    partiale = sum(np.sin(k*phase) * np.exp(-(4+k)*t)/k for k in (1, 2, 3, 5, 7))
                    return .078 * (partiale + .21 * sinus(hz*1.004,t) * np.exp(-3*t))
                add(zeit + j * beat / 2, .68, gezupft)
    hall = audio.copy()
    for versatz, staerke in ((.09, .12), (.21, .08)):
        n = round(versatz * sr)
        hall[n:] += staerke * audio[:-n]
    fade = min(round(sr * .65), len(hall) // 2)
    hall[:fade] *= np.linspace(0, 1, fade)
    hall[-fade:] *= np.linspace(1, 0, fade)
    hall = .85 * hall / np.max(np.abs(hall))
    stereo = np.column_stack((hall, .88*hall + .12*audio))
    with wave.open(str(ziel), 'wb') as datei:
        datei.setparams((2, 2, sr, 0, 'NONE', 'not compressed'))
        datei.writeframes((stereo * 32767).astype('<i2').tobytes())


def ffmpeg(*args):
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', *map(str, args)], check=True)


def spot(ziel, breite, hoehe, szenen):
    sekunden = sum(szene[0] for szene in szenen)
    with tempfile.TemporaryDirectory(prefix='charwali-spot-') as name:
        tmp = Path(name)
        clips = []
        for i, (dauer, titel, text, motiv) in enumerate(szenen):
            bild, clip = tmp / f'{i}.jpg', tmp / f'{i}.mp4'
            zeichne_datei(bild, breite, hoehe, titel, text, motiv, i, len(szenen))
            filterkette = (f'scale={breite*2}:{hoehe*2},zoompan=z=1+on*0.00014:'
                           f'x=iw/2-iw/zoom/2:y=ih/2-ih/zoom/2:d={dauer*30}:s={breite}x{hoehe}:fps=30,'
                           f'fade=t=in:st=0:d=0.25,fade=t=out:st={dauer-.22}:d=0.22,format=yuv420p')
            ffmpeg('-i', bild, '-vf', filterkette, '-c:v', 'libx264', '-threads', '2',
                   '-preset', 'veryfast', '-crf', '22', '-an', clip)
            clips.append(f"file '{clip}'")
        liste = tmp / 'szenen.txt'
        liste.write_text('\n'.join(clips) + '\n')
        audio = tmp / 'musik.wav'
        tonspur(audio, sekunden, breite < hoehe)
        ffmpeg('-f', 'concat', '-safe', '0', '-i', liste, '-i', audio,
               '-c:v', 'copy', '-c:a', 'aac', '-b:a', '192k',
               '-metadata', f'title={TITEL}', '-movflags', '+faststart', ziel)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('ziel', type=Path)
    args = parser.parse_args()
    args.ziel.mkdir(parents=True, exist_ok=True)
    spot(args.ziel / 'charwali-werbespot-15s.mp4', 1080, 1920, KURZ)
    spot(args.ziel / 'charwali-informationsvideo-45s.mp4', 1920, 1080, INFO)
