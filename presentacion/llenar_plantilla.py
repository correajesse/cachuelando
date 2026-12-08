"""Llena la plantilla PROJECT-IIS2026 con lo que realmente hicimos en Cachuelando.

Uso: ~/.local/opt/piper-venv/bin/python llenar_plantilla.py   →  Cachuelando-PROJECT-IIS2026.pptx
(base.pptx es la plantilla con la diapositiva "Final Product" duplicada.)
"""
import copy
from pathlib import Path

from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE, MSO_SHAPE_TYPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.util import Emu, Inches, Pt

HERE = Path(__file__).parent
FOTOS = HERE / 'fotos'
NAVY = RGBColor(0x0B, 0x21, 0x60)
INK = RGBColor(0x1D, 0x24, 0x33)
MUTED = RGBColor(0x4E, 0x58, 0x69)
YELLOW = RGBColor(0xFF, 0xE0, 0x66)
GREEN_NOTE = RGBColor(0xD9, 0xEE, 0xC9)

p = Presentation(HERE / 'base.pptx')
S = list(p.slides)  # 0 portada, 1 canvas, 2 herramientas, 3 IA, 4 casos de uso, 5 producto, 6 producto 2, 7 video, 8 github


def body(slide):
    return next(sh for sh in slide.placeholders if sh.placeholder_format.idx == 1)


def set_para(para, label, text):
    """Deja en el párrafo una parte en negrita (como la plantilla) y el resto normal."""
    runs = para.runs
    for r in runs[2:]:
        r._r.getparent().remove(r._r)
    if label is None:
        runs[0].text = text
        if len(runs) > 1:
            runs[1]._r.getparent().remove(runs[1]._r)
        return
    runs[0].text = label
    if len(runs) > 1:
        runs[1].text = ' ' + text
    else:
        r = para.add_run()
        r.text = ' ' + text


def fill_items(slide, subtitle, items, size=20):
    paras = body(slide).text_frame.paragraphs
    set_para(paras[0], None, subtitle)
    for para, (label, text) in zip(paras[1:], items):
        set_para(para, label, text)
    for para in paras:
        for r in para.runs:
            r.font.size = Pt(size)
    no_autofit(body(slide))


def no_autofit(shape):
    """Quita el encogido automático de la plantilla para que el tamaño elegido se respete."""
    bp = shape.text_frame._txBody.bodyPr
    for child in list(bp):
        if child.tag.endswith('normAutofit') or child.tag.endswith('spAutoFit'):
            bp.remove(child)


def set_year(slide):
    for sh in slide.placeholders:
        if sh.placeholder_format.type is not None and 'DATE' in str(sh.placeholder_format.type):
            for para in sh.text_frame.paragraphs:
                for r in para.runs:
                    r.text = r.text.replace('2022', '2026')


def text_box(slide, x, y, w, h, text, size=14, bold=False, color=INK, align=PP_ALIGN.LEFT, italic=False):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
    para = tf.paragraphs[0]
    para.alignment = align
    r = para.add_run()
    r.text = text
    r.font.size = Pt(size)
    r.font.bold = bold
    r.font.italic = italic
    r.font.color.rgb = color
    return tb


def phone(slide, name, x, y, h, caption):
    w = h * 540 / 1160
    pic = slide.shapes.add_picture(str(FOTOS / f'{name}.png'), Inches(x), Inches(y), height=Inches(h))
    pic.line.color.rgb = RGBColor(0x0E, 0x16, 0x30)
    pic.line.width = Pt(3)
    text_box(slide, x - 0.1, y + h + 0.06, w + 0.2, 0.3, caption, size=12, bold=True, color=NAVY, align=PP_ALIGN.CENTER)
    return w


for s in S:
    set_year(s)

# ---- 1. Portada: el nombre del proyecto está en el diseño de la portada ----
for sh in S[0].slide_layout.shapes:
    if sh.has_text_frame:
        for para in sh.text_frame.paragraphs:
            for r in para.runs:
                if 'Project Name' in r.text:
                    r.text = 'Cachuelando'
S[0].shapes.add_picture(str(FOTOS / 'logo.png'), Inches(10.85), Inches(2.45), height=Inches(1.8))
text_box(S[0], 9.55, 4.55, 3.55, 0.9, 'Tu oficio, tu cachuelo: servicios a domicilio con pago seguro en Ecuador',
         size=16, italic=True, color=MUTED, align=PP_ALIGN.CENTER)

# ---- 2. Canvas: reemplazo las notas de ejemplo por las de Cachuelando ----
canvas = S[1]
for sh in list(canvas.shapes):
    if sh.shape_type == MSO_SHAPE_TYPE.GROUP:
        sh._element.getparent().remove(sh._element)
    elif sh.has_text_frame and 'Nombre del Proyecto' in sh.text_frame.text:
        para = sh.text_frame.paragraphs[0]
        para.runs[-1].text = para.runs[-1].text.rstrip() + ' Cachuelando'


def notes(x0, x1, y0, y1, items, cols=1, color=YELLOW):
    rows = -(-len(items) // cols)
    gap = 0.1
    w = (x1 - x0 - 0.2 - gap * (cols - 1)) / cols
    h = min(0.95, (y1 - y0 - gap * (rows - 1)) / rows)
    for i, t in enumerate(items):
        c, r = i % cols, i // cols
        box = canvas.shapes.add_shape(MSO_SHAPE.RECTANGLE, Inches(x0 + 0.1 + c * (w + gap)), Inches(y0 + r * (h + gap)),
                                      Inches(w), Inches(h))
        box.fill.solid()
        box.fill.fore_color.rgb = color
        box.line.fill.background()
        tf = box.text_frame
        tf.word_wrap = True
        tf.vertical_anchor = MSO_ANCHOR.MIDDLE
        tf.margin_left = tf.margin_right = Inches(0.06)
        tf.margin_top = tf.margin_bottom = Inches(0.03)
        para = tf.paragraphs[0]
        para.alignment = PP_ALIGN.CENTER
        run = para.add_run()
        run.text = t
        run.font.size = Pt(9)
        run.font.color.rgb = INK


notes(1.71, 3.57, 1.2, 5.85, ['Pasarelas de pago: DeUna, Payphone, Kushki',
                              'Ministerio del Interior: certificado de antecedentes',
                              'Ferreterías (Kywi, Disensa): afiches con QR',
                              'SECAP y gremios: certificación de oficios',
                              'Render y Neon: servidor y base de datos'])
notes(3.57, 5.66, 1.2, 3.2, ['Desarrollar la app y el servidor', 'Verificar cédula y antecedentes',
                             'Moderar el chat y atender incidentes'])
notes(3.57, 5.66, 3.6, 5.85, ['App Flutter + API Node.js + PostgreSQL', 'Red de maestros verificados',
                              'Panel admin y soporte'])
notes(5.66, 7.67, 1.2, 5.85, ['Maestro verificado cerca, con precio fijo',
                              'Plata retenida hasta decir “¡Ya quedó!”',
                              'Visita segura: código de llegada y botón de ayuda',
                              'Reembolso si el maestro no llega',
                              'Maestro: cobro garantizado y clientes verificados'])
notes(7.67, 9.76, 1.2, 3.2, ['Calificaciones de ambos lados', 'Avisos en la app', 'Reclamos y mediación'])
notes(7.67, 9.76, 3.6, 5.85, ['App Android (APK con QR)', 'Versión web', 'Afiches QR en ferreterías',
                              'TikTok, Facebook e Instagram'])
notes(9.76, 11.7, 1.2, 5.85, ['Hogares urbanos (piloto en Ibarra)', 'Adultos mayores que necesitan ayuda confiable',
                              'Pequeños negocios y arrendadores',
                              'Maestros de 5 oficios: gasfitería, electricidad, cerrajería, pintura, carpintería'])
notes(2.9, 6.67, 6.45, 7.45, ['Servidor y base de datos (hoy $0 con planes gratis)', 'Comisión de la pasarela',
                              'Soporte, verificación y marketing'], cols=3)
notes(8.45, 11.7, 6.45, 7.45, ['10% en trabajos menores a $100; 5% desde $100', 'Plan Destacado para maestros',
                               'Publicidad de ferreterías'], cols=3, color=GREEN_NOTE)

# ---- 3. Herramientas con su versión ----
fill_items(S[2], 'Herramientas y versiones que usamos para construir y publicar Cachuelando', [
    ('Lenguaje y framework:', 'Flutter 3.50.1 con Dart 3.14 (app Android y web); Node.js 26.14 (local) y 22 (Render) con Express 5.3 (API).'),
    ('Editor (IDE):', 'Claude Code (app de escritorio de Claude); Android SDK 36/37 y JDK 21 para compilar el APK.'),
    ('Base de datos / backend:', 'PostgreSQL 17 (local, en Podman) y PostgreSQL 18.7 en Neon; API REST propia con JWT 9.0.3 y bcryptjs 3.0.3.'),
    ('Diseño UI:', 'Material 3 de Flutter; logo dibujado en SVG con ImageMagick 7.1 y flutter_launcher_icons 0.14.4.'),
    ('Despliegue / hosting:', 'Render (API, web y panel), Neon (base de datos), GitHub (código) y APK por QR en /descargar.'),
    ('Otras librerías:', 'http 1.6, shared_preferences 2.5.6, qr_flutter 4.1 (pago DeUna), url_launcher 6.3.3, share_plus 13.3.1, flutter_local_notifications 23.0.4; video con ffmpeg 7.0.2 y voz Piper.'),
])

# ---- 4. Uso de IA ----
fill_items(S[3], 'Herramientas de IA que usamos y para qué', [
    ('Herramientas de IA:', 'Claude (Claude Code, modelo Claude Opus 5.5) en la app de escritorio de Claude.'),
    ('¿Para qué?', 'Generar el código de la app y del servidor, corregir errores, diseñar pantallas y el logo, probar la app en el celular, publicarla en Render y Neon, y armar el video demo.'),
    ('Porcentaje aproximado', 'de código generado con IA: más del 75%. Nosotros definimos qué hacer, revisamos y probamos.'),
    ('Ejemplo concreto:', 'pedimos “si aceptan y no llegan deberían tener una sanción, como un día sin poder aceptar trabajos”; resultó el reembolso con un toque y la pausa de 1 día, 7 días y bloqueo, con pruebas.'),
    ('¿La app usa IA por dentro?', 'No. El filtro del chat usa reglas (expresiones regulares), sin APIs de OpenAI ni Gemini.'),
])

# ---- 5. Casos de uso ----
cu = S[4]
set_para(body(cu).text_frame.paragraphs[0], None,
         'Casos de uso de la app (en verde, los de seguridad)')
for sh in list(cu.shapes):
    if sh.shape_type == MSO_SHAPE_TYPE.PICTURE:
        sh._element.getparent().remove(sh._element)
cu.shapes.add_picture(str(HERE / 'casos-de-uso.png'), Inches(1.75), Inches(1.95), height=Inches(5.35))

# ---- 6 y 7. Producto final: capturas reales ----
prod1, prod2 = S[5], S[6]
set_para(body(prod1).text_frame.paragraphs[0], None,
         'Capturas reales de la app en un celular Android (vista de la clienta)')
x = 0.85
for name, cap in [('home-cliente', 'Buscar maestros'), ('perfil-maestro', 'Perfil y precio fijo'), ('pedir', 'Pedir el servicio'),
                  ('deuna-qr', 'Pago con QR de DeUna'), ('ya-quedo', '“¡Ya quedó!”')]:
    x += phone(prod1, name, x, 1.95, 4.55, cap) + 0.25

for sh in prod2.placeholders:
    if sh.placeholder_format.type is not None and 'TITLE' in str(sh.placeholder_format.type):
        runs = sh.text_frame.paragraphs[0].runs
        runs[0].text = 'Final Product (II)'
        for r in runs[1:]:
            r._r.getparent().remove(r._r)
set_para(body(prod2).text_frame.paragraphs[0], None,
         'Maestro, seguridad de la visita y panel de administración')
x = 0.7
for name, cap in [('maestro-solicitud', 'Maestro: dirección oculta'), ('quien-va', '¿Quién va? + código'),
                  ('no-llego', 'Reembolso si no llega')]:
    x += phone(prod2, name, x, 1.95, 4.45, cap) + 0.22
adm = prod2.shapes.add_picture(str(FOTOS / 'admin.png'), Inches(x + 0.05), Inches(2.5), width=Inches(12.75 - x))
adm.line.color.rgb = RGBColor(0xC9, 0xD3, 0xEE)
adm.line.width = Pt(1)
text_box(prod2, x + 0.05, 2.5 + adm.height / 914400 + 0.08, 12.75 - x, 0.3, 'Panel admin: incidentes, indicadores y ranking',
         size=12, bold=True, color=NAVY, align=PP_ALIGN.CENTER)

# ---- 8. Video ----
vid = S[7]
set_para(body(vid).text_frame.paragraphs[0], None,
         'Video del funcionamiento de la app (2 min 15 s, con narración)')
vid.shapes.add_movie(str(HERE.parent / 'Cachuelando-demo.mp4'), Inches(2.87), Inches(2.0), Inches(7.6), Inches(4.275),
                     poster_frame_image=str(FOTOS / 'video-portada.png'), mime_type='video/mp4')

# ---- 9. GitHub y entregables ----
paras = body(S[8]).text_frame.paragraphs
set_para(paras[0], None, 'Entregables del proyecto')
set_para(paras[1], 'Repositorio en GitHub:', 'https://github.com/correajesse/cachuelando')
set_para(paras[2], 'Código fuente:', 'app/ (Flutter, .dart), backend/ (Node.js, .js) y SQL; el README explica cómo correrlo.')
set_para(paras[3], 'Presentación y video:', 'Cachuelando-PROJECT-IIS2026.pptx y Cachuelando-demo.mp4 (2 min 15 s)')
set_para(paras[4], 'App publicada:', 'cachuelando.onrender.com (APK con QR en /descargar)')
set_para(paras[5], None, 'Entrega: todo en una carpeta .zip con nombre y apellido, en el OneDrive:')
for para in paras:
    for r in para.runs:
        r.font.size = Pt(22)
no_autofit(body(S[8]))
for sh in S[8].shapes:
    if sh.has_text_frame and 'PROJECT_BIO' in sh.text_frame.text:
        sh.top = Inches(4.95)
set_para(paras[7], 'NOTA: ', 'el código es reproducible en otra computadora con los pasos del README (40 pruebas automáticas).')

out = HERE / 'Cachuelando-PROJECT-IIS2026.pptx'
p.save(out)
print('listo', out)
