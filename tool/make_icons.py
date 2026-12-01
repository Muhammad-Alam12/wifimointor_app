"""Generates the launcher icon, adaptive icon layers and splash logo."""
import math, os
from PIL import Image, ImageDraw, ImageFilter

RES = 'android/app/src/main/res'
S = 1024
C1, C2 = (37, 99, 235), (13, 148, 136)   # blue-600 -> teal-600

def gradient(size, c1=C1, c2=C2):
    img = Image.new('RGB', (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * size)
            px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))
    return img

def glyph(size, scale=1.0):
    """White Wi-Fi arcs with a pulse dot, centred, on transparent background."""
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy = size / 2, size / 2 + size * 0.17 * scale
    w = int(size * 0.062 * scale)
    for i, r in enumerate([0.40, 0.28, 0.16]):
        rr = size * r * scale
        alpha = [235, 245, 255][i]
        d.arc([cx - rr, cy - rr, cx + rr, cy + rr], start=225, end=315, fill=(255, 255, 255, alpha), width=w)
    dot = size * 0.055 * scale
    d.ellipse([cx - dot, cy - dot, cx + dot, cy + dot], fill=(255, 255, 255, 255))
    # small live pulse ring accent
    rr = size * 0.09 * scale
    ax, ay = cx + size * 0.25 * scale, cy - size * 0.44 * scale
    d.ellipse([ax - rr * 0.45, ay - rr * 0.45, ax + rr * 0.45, ay + rr * 0.45], fill=(94, 234, 212, 255))
    return img

def rounded_mask(size, radius):
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
    return m

def circle_mask(size):
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).ellipse([0, 0, size - 1, size - 1], fill=255)
    return m

base = gradient(S).convert('RGBA')
legacy = base.copy(); legacy.alpha_composite(glyph(S, 0.95))
round_ = legacy.copy()
legacy.putalpha(rounded_mask(S, int(S * 0.22)))
round_.putalpha(circle_mask(S))
os.makedirs('assets/branding', exist_ok=True)
legacy.save('assets/branding/app_icon_1024.png')

dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
fg = glyph(S, 0.62)  # adaptive foreground: keep inside the 66/108 safe zone
bg = gradient(S)
for k, f in dens.items():
    d = f'{RES}/mipmap-{k}'; os.makedirs(d, exist_ok=True)
    n = int(48 * f)
    legacy.resize((n, n), Image.LANCZOS).save(f'{d}/ic_launcher.png')
    round_.resize((n, n), Image.LANCZOS).save(f'{d}/ic_launcher_round.png')
    a = int(108 * f)
    fg.resize((a, a), Image.LANCZOS).save(f'{d}/ic_launcher_foreground.png')
    bg.resize((a, a), Image.LANCZOS).save(f'{d}/ic_launcher_background.png')
    dd = f'{RES}/drawable-{k}'; os.makedirs(dd, exist_ok=True)
    # splash logo: Android 12 splash shows icon inside a 160dp circle, design 288dp canvas
    sp = int(288 * f) if f <= 3 else int(288 * f)
    glyph(S, 0.55).resize((sp, sp), Image.LANCZOS).save(f'{dd}/splash_logo.png')
    # pre-Android-12 splash: rounded icon 120dp
    s2 = int(120 * f)
    legacy.resize((s2, s2), Image.LANCZOS).save(f'{dd}/splash_icon_legacy.png')

os.makedirs(f'{RES}/mipmap-anydpi-v26', exist_ok=True)
xml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
'''
for n in ('ic_launcher', 'ic_launcher_round'):
    open(f'{RES}/mipmap-anydpi-v26/{n}.xml', 'w').write(xml)
# Play Store 512 icon
legacy.resize((512, 512), Image.LANCZOS).save('assets/branding/play_store_icon_512.png')
print('done')
