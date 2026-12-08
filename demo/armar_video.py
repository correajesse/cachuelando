#!/usr/bin/env python3
"""Arma el video demo de Cachuelando: fondo de marca + grabación del celular + títulos + voz.

Uso:  python3 armar_video.py          (deja el resultado en demo/Cachuelando-demo.mp4)
Requiere: ffmpeg en ~/.local/opt/ffmpeg, Pillow, las grabaciones en rec/ y la voz en voz/.
"""
import json
import os
import subprocess
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

DEMO = Path(__file__).resolve().parent
FF = os.path.expanduser('~/.local/opt/ffmpeg/ffmpeg')
FP = os.path.expanduser('~/.local/opt/ffmpeg/ffprobe')
OUT = DEMO / 'build'
OUT.mkdir(exist_ok=True)
W, H = 1920, 1080
NAVY, NAVY2, BLUE, GREEN, WHITE = (11, 33, 96), (22, 52, 140), (58, 174, 226), (76, 140, 63), (255, 255, 255)
BOLD = '/usr/share/fonts/open-sans/OpenSans-Bold.ttf'
REG = '/usr/share/fonts/open-sans/OpenSans-Regular.ttf'
EXTRA = '/usr/share/fonts/open-sans/OpenSans-ExtraBold.ttf'
LOGO = Image.open(DEMO.parent / 'app/assets/logo/icon.png').convert('RGBA')

# Ventana del celular en el cuadro
PH_X, PH_Y, PH_W, PH_H = 300, 50, 466, 980
CROP_TOP, CROP_BOTTOM = 46, 18  # barra de estado y barra de gestos (grabación a 540x1200)

SEGMENTS = [
    # id, voz, grabación(es), título, puntos
    ('01', '01-intro', None, None, None),
    ('02', '02-login', ['02-login'], 'Descarga y registro',
     ['Se descarga escaneando un QR', 'Registro con cédula validada', 'Cliente o maestro en la misma app']),
    ('03', '03-buscar', ['03-buscar'], 'Buscar un maestro',
     ['Solo maestros verificados', 'Ordenados por cercanía', 'Precio fijo y reseñas reales']),
    ('04', '04-pedir', ['04-pedir'], 'Pedir el servicio',
     ['Día, hora y qué pasó', 'Dirección protegida hasta pagar', 'No se cobra hasta que acepte']),
    ('05', '05-aceptar', ['05-aceptar'], 'El maestro acepta',
     ['Le llega el aviso al instante', 'Ve que la clienta está verificada', '15 minutos para responder']),
    ('06', '06-pagar', ['06-pagar'], 'Pago con DeUna',
     ['Se paga escaneando un QR', 'La plata queda retenida', 'Demo: no se cobra de verdad']),
    ('07', '07-seguridad', ['07-seguridad'], '¿Quién va a tu casa?',
     ['Cédula y antecedentes revisados', 'Código de llegada de 4 dígitos', 'Compartir visita y botón de ayuda']),
    ('08', '08-chat', ['08-chat'], 'Chat anti-evasión',
     ['Bloquea teléfonos, correos y redes', '1.ª advertencia · 2.ª suspensión', '3.ª vez: cuenta bloqueada']),
    ('09', '09-llegada', ['09-llegada'], 'Llegada segura',
     ['Dirección exacta solo ahora', 'El maestro escribe el código', '5 errores: alerta a la clienta']),
    ('10', '10-terminar', ['10a-terminar', '10b-yaquedo'], '¡Ya quedó!',
     ['El maestro marca "Terminé"', 'La clienta confirma y califica', 'Pago liberado, menos 10% de comisión']),
    ('11', '11-nollego', ['11-nollego'], 'Si el maestro no llega',
     ['Reembolso con un solo toque', 'A los 45 min de la hora acordada', 'Falta: 1 día sin trabajos nuevos']),
    ('12', '12-pagos', ['12-pagos'], 'Pagos al maestro',
     ['Retenido · Por transferir · Transferido', 'Cuenta bancaria registrada', 'Transferencias semanales']),
    ('13', '13-admin', None, None, None),
    ('14', '14-cierre', None, None, None),
]


def run(cmd):
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def duration(path):
    return float(subprocess.check_output([FP, '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', str(path)]))


def gradient():
    img = Image.new('RGB', (W, H), NAVY)
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=tuple(int(NAVY2[i] * (1 - t) + NAVY[i] * t) for i in range(3)))
    # Círculo decorativo suave
    glow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(glow).ellipse((1250, -350, 2350, 650), fill=40)
    img.paste(Image.new('RGB', (W, H), BLUE), (0, 0), glow.filter(ImageFilter.GaussianBlur(120)))
    return img


def paste_logo(img, x, y, size):
    logo = LOGO.resize((size, size), Image.LANCZOS)
    mask = Image.new('L', (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size, size), int(size * 0.22), fill=255)
    img.paste(logo, (x, y), mask)


def phone_slide(n, title, points, step, total):
    img = gradient()
    d = ImageDraw.Draw(img)
    # Marco del celular con sombra
    shadow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle((PH_X - 6, PH_Y + 4, PH_X + PH_W + 26, PH_Y + PH_H + 34), 60, fill=140)
    img.paste((0, 0, 0), (0, 0), shadow.filter(ImageFilter.GaussianBlur(25)))
    d.rounded_rectangle((PH_X - 16, PH_Y - 16, PH_X + PH_W + 16, PH_Y + PH_H + 16), 52, fill=(8, 14, 40))
    # Texto
    x = 930
    d.text((x, 250), f'{step:02d} / {total:02d}', font=ImageFont.truetype(BOLD, 30), fill=BLUE)
    d.text((x, 295), title, font=ImageFont.truetype(EXTRA, 72), fill=WHITE)
    f = ImageFont.truetype(REG, 40)
    y = 450
    for p in points:
        d.ellipse((x, y + 6, x + 44, y + 50), fill=GREEN)
        d.line([(x + 11, y + 29), (x + 19, y + 38), (x + 34, y + 19)], fill=WHITE, width=6, joint='curve')
        d.text((x + 70, y), p, font=f, fill=WHITE)
        y += 95
    paste_logo(img, 1700, 930, 110)
    d.text((1690, 1046), 'Cachuelando', font=ImageFont.truetype(BOLD, 22), fill=(200, 210, 240), anchor='rm')
    path = OUT / f'bg-{n}.png'
    img.save(path)
    return path


def title_card(n, big, sub, foot, logo_size=260):
    img = gradient()
    d = ImageDraw.Draw(img)
    paste_logo(img, (W - logo_size) // 2, 190, logo_size)
    d.text((W // 2, 560), big, font=ImageFont.truetype(EXTRA, 110), fill=WHITE, anchor='mm')
    d.text((W // 2, 670), sub, font=ImageFont.truetype(REG, 44), fill=(210, 220, 245), anchor='mm')
    d.text((W // 2, 800), foot, font=ImageFont.truetype(BOLD, 34), fill=BLUE, anchor='mm')
    path = OUT / f'bg-{n}.png'
    img.save(path)
    return path


def admin_frames():
    """Panel admin a pantalla completa con un título arriba."""
    paths = []
    for i, name in enumerate(['admin-arriba', 'admin-usuarios']):
        shot = Image.open(DEMO / 'fotos' / f'{name}.png').convert('RGB')
        shot = shot.resize((W - 160, int(shot.height * (W - 160) / shot.width)), Image.LANCZOS).crop((0, 0, W - 160, H - 170))
        img = gradient()
        d = ImageDraw.Draw(img)
        d.text((80, 40), 'Panel de administración', font=ImageFont.truetype(EXTRA, 56), fill=WHITE)
        d.text((W - 80, 75), 'cachuelando.onrender.com/admin', font=ImageFont.truetype(BOLD, 28), fill=BLUE, anchor='rm')
        mask = Image.new('L', shot.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, shot.width, shot.height), 24, fill=255)
        img.paste(shot, (80, 140), mask)
        p = OUT / f'bg-13-{i}.png'
        img.save(p)
        paths.append(p)
    return paths


def build_segment(n, voice, recs, title, points, step, total):
    wav = DEMO / 'voz' / f'{voice}.wav'
    dur = duration(wav) + 1.2
    out = OUT / f'seg-{n}.mp4'
    audio = ['-i', str(wav)]
    afilter = f'[a0]adelay=500|500,apad,atrim=0:{dur:.2f}[a]'
    vcodec = ['-c:v', 'libx264', '-preset', 'medium', '-crf', '20', '-pix_fmt', 'yuv420p', '-r', '30',
              '-c:a', 'aac', '-b:a', '160k', '-ar', '48000', '-ac', '2']
    if recs:
        bg = phone_slide(n, title, points, step, total)
        inputs = ['-loop', '1', '-i', str(bg)]
        chains, labels = [], []
        total_rec = sum(duration(DEMO / 'rec' / f'{r}.mp4') for r in recs)
        speed = min(3.0, max(1.0, total_rec / (dur - 0.6)))
        for i, r in enumerate(recs):
            inputs += ['-i', str(DEMO / 'rec' / f'{r}.mp4')]
            chains.append(f'[{i + 1}:v]fps=30,crop=540:{1200 - CROP_TOP - CROP_BOTTOM}:0:{CROP_TOP},'
                          f'scale={PH_W}:{PH_H}:flags=lanczos,setpts=(PTS-STARTPTS)/{speed:.3f},setsar=1[r{i}]')
            labels.append(f'[r{i}]')
        concat = f'{"".join(labels)}concat=n={len(recs)}:v=1:a=0,tpad=stop_mode=clone:stop_duration=60[ph]'
        # Esquinas redondeadas para la pantalla
        mask = OUT / 'mask.png'
        if not mask.exists():
            m = Image.new('L', (PH_W, PH_H), 0)
            ImageDraw.Draw(m).rounded_rectangle((0, 0, PH_W, PH_H), 40, fill=255)
            m.save(mask)
        inputs += ['-loop', '1', '-i', str(mask)]
        mi = len(recs) + 1
        vf = ';'.join(chains + [concat,
                                f'[{mi}:v]format=gray,scale={PH_W}:{PH_H}[m]',
                                '[ph][m]alphamerge[phr]',
                                f'[0:v][phr]overlay={PH_X}:{PH_Y}:shortest=0,trim=0:{dur:.2f},'
                                f'fade=in:0:12,fade=out:st={dur - 0.4:.2f}:d=0.4[v]'])
        ai = mi + 1
        cmd = [FF, '-y', *inputs, *audio, '-filter_complex',
               vf + ';' + afilter.replace('[a0]', f'[{ai}:a]'), '-map', '[v]', '-map', '[a]', '-t', f'{dur:.2f}', *vcodec, str(out)]
    else:
        if n == '13':
            frames = admin_frames()
            half = dur / 2
            inputs = ['-loop', '1', '-framerate', '30', '-t', f'{half:.2f}', '-i', str(frames[0]),
                      '-loop', '1', '-framerate', '30', '-t', f'{half + 0.6:.2f}', '-i', str(frames[1])]
            vf = (f'[0:v]zoompan=z=\'min(zoom+0.0006,1.06)\':d=1:s={W}x{H}:fps=30,trim=0:{half:.2f}[a1];'
                  f'[1:v]zoompan=z=\'min(zoom+0.0006,1.06)\':d=1:s={W}x{H}:fps=30,trim=0:{half + 0.6:.2f}[a2];'
                  f'[a1][a2]xfade=transition=fade:duration=0.6:offset={half - 0.6:.2f},'
                  f'fade=in:0:12,fade=out:st={dur - 1.0:.2f}:d=0.4[v]')
            ai = 2
        else:
            if n == '01':
                bg = title_card(n, 'Cachuelando', 'Tu oficio, tu cachuelo: servicios a domicilio con pago seguro',
                                'Demo de la app · PROJECT-IIS2026 · Yachay Tech')
            else:
                bg = title_card(n, '¡Gracias!', 'Flutter · Node.js + Express · PostgreSQL · Render + Neon',
                                'cachuelando.onrender.com/descargar')
            inputs = ['-loop', '1', '-framerate', '30', '-i', str(bg)]
            vf = (f'[0:v]scale={W * 2}:{H * 2},zoompan=z=\'min(zoom+0.0004,1.05)\':x=\'iw/2-(iw/zoom/2)\':'
                  f'y=\'ih/2-(ih/zoom/2)\':d=1:s={W}x{H}:fps=30,trim=0:{dur:.2f},'
                  f'fade=in:0:15,fade=out:st={dur - 0.5:.2f}:d=0.5[v]')
            ai = 1
        cmd = [FF, '-y', *inputs, *audio, '-filter_complex', vf + ';' + afilter.replace('[a0]', f'[{ai}:a]'),
               '-map', '[v]', '-map', '[a]', '-t', f'{dur:.2f}', *vcodec, str(out)]
    try:
        run(cmd)
    except subprocess.CalledProcessError as e:
        print(e.stderr.decode()[-2000:])
        raise
    print(f'segmento {n}: {dur:.1f}s')
    return out


def main():
    total = sum(1 for s in SEGMENTS if s[2])
    step = 0
    parts = []
    for n, voice, recs, title, points in SEGMENTS:
        if recs:
            step += 1
        parts.append(build_segment(n, voice, recs, title, points, step, total))
    lst = OUT / 'lista.txt'
    lst.write_text(''.join(f"file '{p}'\n" for p in parts))
    final = DEMO / 'Cachuelando-demo.mp4'
    run([FF, '-y', '-f', 'concat', '-safe', '0', '-i', str(lst), '-c', 'copy', '-movflags', '+faststart', str(final)])
    print('LISTO', final, f'{duration(final):.1f}s')


if __name__ == '__main__':
    main()
