# Gera os arquivos de marca do app a partir da logo original (branding/logo_original.jpg):
#   - apps/flutter_app/assets/branding/emblem.png      emblema "V" com fundo transparente (uso nas telas)
#   - apps/flutter_app/assets/branding/background.jpg  logo inteira, para papel de parede
#   - apps/flutter_app/windows/runner/resources/app_icon.ico  ícone do programa (16 a 256 px)
# Uso: python tools/make_branding.py   (precisa do pacote Pillow)
import pathlib
import shutil

from PIL import Image, ImageDraw, ImageFilter

root = pathlib.Path(__file__).resolve().parent.parent
src = root / 'branding' / 'logo_original.jpg'
assets = root / 'apps' / 'flutter_app' / 'assets' / 'branding'
assets.mkdir(parents=True, exist_ok=True)
ico_path = root / 'apps' / 'flutter_app' / 'windows' / 'runner' / 'resources' / 'app_icon.ico'

im = Image.open(src).convert('RGB')
W, H = im.size
px = im.load()


def is_stroke(p):
    return max(p) - min(p) > 80 and max(p) > 140  # traço colorido, não o fundo escuro


# O texto "V Iptv" começa logo à direita do emblema. Na logo original (2000x2000): o braço direito do
# emblema vai até x~867; o "V" do texto começa em x~872, na faixa de altura y>925.
def in_emblem(x, y):
    sx, sy = x * 2000 / W, y * 2000 / H
    return sx <= 868 and not (sy > 925 and sx > 845)


# 1) Caixa do emblema.
xs, ys = [], []
for y in range(0, H, 2):
    for x in range(0, W // 2, 2):
        if in_emblem(x, y) and is_stroke(px[x, y]):
            xs.append(x)
            ys.append(y)
x0, y0, x1, y1 = min(xs), min(ys), max(xs), max(ys)
side = int(max(x1 - x0, y1 - y0) * 1.10)  # 5% de margem de cada lado
cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
box = (cx - side // 2, cy - side // 2, cx + side // 2, cy + side // 2)
crop = im.crop(box)
# Apaga do recorte tudo o que não é emblema (pedaço do texto que cai dentro da margem).
cpx = crop.load()
for y in range(crop.size[1]):
    for x in range(crop.size[0]):
        if not in_emblem(box[0] + x, box[1] + y):
            cpx[x, y] = (8, 12, 20)

# 2) Emblema com fundo transparente: opacidade pelo "quanto é colorido" (o fundo é quase preto/cinza).
def to_transparent(img):
    out = Image.new('RGBA', img.size)
    src_px, out_px = img.load(), out.load()
    for y in range(img.size[1]):
        for x in range(img.size[0]):
            r, g, b = src_px[x, y]
            chroma = max(r, g, b) - min(r, g, b)
            a = max(0, min(255, (chroma - 40) * 3))
            out_px[x, y] = (r, g, b, a)
    return out


emblem = to_transparent(crop).resize((512, 512), Image.LANCZOS)
emblem.save(assets / 'emblem.png', optimize=True)

# 3) Papel de parede: a logo inteira (já tem o fundo escuro em degradê).
shutil.copyfile(src, assets / 'background.jpg')

# 4) Ícone: emblema sobre quadrado escuro arredondado (fica visível em barra de tarefas clara ou escura).
def icon_image(size):
    s = 1024
    base = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    bg = Image.new('RGBA', (s, s), (11, 14, 24, 255))
    # leve degradê roxo -> azul, como o fundo da logo
    grad = Image.new('RGBA', (s, s))
    gpx = grad.load()
    for y in range(s):
        for x in range(s):
            t = (x + (s - y)) / (2 * s)
            gpx[x, y] = (int(28 * (1 - t) + 2 * t), int(10 * (1 - t) + 40 * t), int(40 * (1 - t) + 48 * t), 255)
    bg = Image.alpha_composite(bg, Image.blend(bg, grad, 0.9))
    mask = Image.new('L', (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, s - 1, s - 1), radius=int(s * 0.22), fill=255)
    base.paste(bg, (0, 0), mask)
    if size <= 24:
        # Em 16/24 px os traços finos do emblema viram borrão: versão simplificada, um "V" grosso
        # com o mesmo degradê roxo -> ciano da logo.
        base.alpha_composite(simple_v(s))
    else:
        e = to_transparent(crop).resize((int(s * 0.80), int(s * 0.80)), Image.LANCZOS)
        if size <= 32:
            e = e.filter(ImageFilter.MaxFilter(9))  # engrossa um pouco os traços
        off = (s - e.size[0]) // 2
        base.alpha_composite(e, (off, off))
    return base.resize((size, size), Image.LANCZOS)


def simple_v(s):
    shape = Image.new('L', (s, s), 0)
    d = ImageDraw.Draw(shape)
    t = s * 0.17  # espessura do traço
    top, bottom = s * 0.20, s * 0.82
    left, right, mid = s * 0.16, s * 0.84, s * 0.50
    d.polygon([(left, top), (left + t * 1.15, top), (mid, bottom - t * 1.6), (right - t * 1.15, top),
               (right, top), (mid + t * 0.55, bottom), (mid - t * 0.55, bottom)], fill=255)
    grad = Image.new('RGBA', (s, s))
    g = grad.load()
    for y in range(s):
        for x in range(s):
            k = min(1.0, max(0.0, (x / s) * 0.6 + (1 - y / s) * 0.6 - 0.1))
            g[x, y] = (int(146 * (1 - k) + 7 * k), int(54 * (1 - k) + 236 * k), int(253 * (1 - k) + 255 * k), 255)
    out = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    out.paste(grad, (0, 0), shape)
    return out


sizes = [16, 24, 32, 48, 64, 128, 256]
imgs = [icon_image(n) for n in sizes]
imgs[-1].save(ico_path, format='ICO', sizes=[(n, n) for n in sizes], append_images=imgs[:-1])
imgs[-1].save(root / 'branding' / 'icon_preview_256.png')
imgs[0].resize((128, 128), Image.NEAREST).save(root / 'branding' / 'icon_preview_16_ampliado.png')
imgs[2].resize((128, 128), Image.NEAREST).save(root / 'branding' / 'icon_preview_32_ampliado.png')
print('emblema', box, '-> ok')
print('icone', ico_path)

# 5) Android: ícone do celular (mipmap) e banner da Android TV.
android_res = root / 'apps' / 'flutter_app' / 'android' / 'app' / 'src' / 'main' / 'res'
if android_res.exists():
    # Ícone "antigo" (Android < 8): quadrado arredondado, igual ao do Windows.
    for folder, px_size in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        icon_image(px_size).save(android_res / f'mipmap-{folder}' / 'ic_launcher.png', optimize=True)
    # Ícone adaptativo (Android 8+): fundo escuro + emblema; o fabricante recorta em círculo/quadrado.
    # A camada tem 108 dp; só os 66 dp do centro aparecem com certeza -> emblema em ~58%.
    for folder, px_size in {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}.items():
        fg = Image.new('RGBA', (px_size, px_size), (0, 0, 0, 0))
        e = to_transparent(crop).resize((int(px_size * 0.58),) * 2, Image.LANCZOS)
        off = (px_size - e.size[0]) // 2
        fg.alpha_composite(e, (off, off))
        fg.save(android_res / f'mipmap-{folder}' / 'ic_launcher_foreground.png', optimize=True)
    (android_res / 'mipmap-anydpi-v26').mkdir(exist_ok=True)
    (android_res / 'mipmap-anydpi-v26' / 'ic_launcher.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '</adaptive-icon>\n', encoding='utf-8')
    (android_res / 'values' / 'ic_launcher_background.xml').write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        '    <color name="ic_launcher_background">#0B0E18</color>\n</resources>\n', encoding='utf-8')
    # Banner da Android TV (320x180): logo inteira (emblema + "V Iptv") sobre o fundo da própria logo.
    lx0, ly0, lx1, ly1 = 0, 0, 0, 0
    xs3, ys3 = [], []
    for y in range(0, H, 3):
        for x in range(0, W, 3):
            if is_stroke(px[x, y]):
                xs3.append(x)
                ys3.append(y)
    lx0, ly0, lx1, ly1 = min(xs3), min(ys3), max(xs3), max(ys3)
    bw, bh = 320, 180
    mw, mh = (lx1 - lx0), (ly1 - ly0)
    # caixa com proporção 16:9 em volta do logotipo, com margem
    cw = max(mw * 1.18, mh * 1.18 * bw / bh)
    ch = cw * bh / bw
    ccx, ccy = (lx0 + lx1) / 2, (ly0 + ly1) / 2
    banner = im.crop((int(ccx - cw / 2), int(ccy - ch / 2), int(ccx + cw / 2), int(ccy + ch / 2))).resize((bw, bh), Image.LANCZOS)
    (android_res / 'drawable-xhdpi').mkdir(exist_ok=True)
    banner.save(android_res / 'drawable-xhdpi' / 'tv_banner.png', optimize=True)
    banner.save(root / 'branding' / 'tv_banner_preview.png')
    print('android: icones e banner da TV')

# 6) Imagens da Play Store (ficam em branding/play_store/; são enviadas à mão no Play Console).
#    - icone_512.png: 512x512, quadrado cheio (o Google arredonda os cantos sozinho).
#    - destaque_1024x500.png: "gráfico de recursos", sem transparência.
play = root / 'branding' / 'play_store'
play.mkdir(exist_ok=True)
s = 1024
sq = Image.new('RGBA', (s, s), (11, 14, 24, 255))
gpx = sq.load()
for y in range(s):
    for x in range(s):
        t = (x + (s - y)) / (2 * s)
        r, g, b = int(28 * (1 - t) + 2 * t), int(10 * (1 - t) + 40 * t), int(40 * (1 - t) + 48 * t)
        gpx[x, y] = (int(11 * 0.1 + r * 0.9), int(14 * 0.1 + g * 0.9), int(24 * 0.1 + b * 0.9), 255)
e = to_transparent(crop).resize((int(s * 0.74),) * 2, Image.LANCZOS)
sq.alpha_composite(e, ((s - e.size[0]) // 2,) * 2)
sq.resize((512, 512), Image.LANCZOS).save(play / 'icone_512.png', optimize=True)
fw, fh = 1024, 500
xs3, ys3 = [], []
for y in range(0, H, 3):
    for x in range(0, W, 3):
        if is_stroke(px[x, y]):
            xs3.append(x)
            ys3.append(y)
lx0, ly0, lx1, ly1 = min(xs3), min(ys3), max(xs3), max(ys3)
cw = max((lx1 - lx0) * 1.35, (ly1 - ly0) * 1.35 * fw / fh)
ch = cw * fh / fw
ccx, ccy = (lx0 + lx1) / 2, (ly0 + ly1) / 2
box = (int(ccx - cw / 2), int(ccy - ch / 2), int(ccx + cw / 2), int(ccy + ch / 2))
# se a caixa passar da borda da logo, completa com a cor do fundo
canvas = Image.new('RGB', (box[2] - box[0], box[3] - box[1]), px[5, H // 2])
canvas.paste(im, (-box[0], -box[1]))
canvas.resize((fw, fh), Image.LANCZOS).save(play / 'destaque_1024x500.png', optimize=True)
print('play store:', play)
