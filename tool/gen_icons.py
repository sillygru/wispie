"""Regenerates platform icons and the splash images. Needs Pillow.

Layout: assets/icons/<id>/{source.svg|source.png, preview.png, window.png}.
`new` (the default) is built into every primary platform slot. Its rendered
sources are in assets/icons/new/src: icon.png (square), layer.png (Android
layer: ghost only, icon in the middle two thirds) and the two splash parts,
which share that layer's canvas.
`classic` and `wordmark` are frozen variants whose files were created once. See
assets/icons/README.md to add a variant.

Per-platform shaping: macOS gets an inset squircle with a soft shadow (the OS
does not mask), Windows/Linux get a rounded square, iOS gets a flat full-bleed
square (the OS masks), Android gets adaptive layers plus a rounded legacy icon.
"""
import os, re
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
ART = "assets/icons/new/src"

SRC = Image.open(f"{ART}/icon.png").convert("RGBA")
LAYER = Image.open(f"{ART}/layer.png").convert("RGBA")


def small(img):
    # The art has a handful of colours; a palette cuts the file to a fraction.
    return img.quantize(128, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)


def save(img, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)


def mask_rounded(size, frac):
    s = size * 4
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, s - 1, s - 1), radius=int(s * frac), fill=255)
    return m.resize((size, size), Image.LANCZOS)


def mask_squircle(size, n=5.0):
    s = size * 4
    pts = []
    import math
    for i in range(720):
        t = 2 * math.pi * i / 720
        c, sn = math.cos(t), math.sin(t)
        x = abs(c) ** (2 / n) * (1 if c >= 0 else -1)
        y = abs(sn) ** (2 / n) * (1 if sn >= 0 else -1)
        pts.append(((x + 1) / 2 * (s - 1), (y + 1) / 2 * (s - 1)))
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return m.resize((size, size), Image.LANCZOS)


def rounded(img, size, frac=0.2237):
    out = img.resize((size, size), Image.LANCZOS)
    out.putalpha(mask_rounded(size, frac))
    return out


def flat(img, size):
    out = img.resize((size, size), Image.LANCZOS)
    bg = Image.new("RGB", out.size, (0, 0, 0))
    bg.paste(out, mask=out.split()[3])
    return bg


def mac(img, size):
    # Apple template: 824px body in a 1024 canvas, shadow offset down.
    k = size / 1024
    body = round(824 * k)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    art = img.resize((body, body), Image.LANCZOS)
    m = mask_squircle(body)
    off = (size - body) // 2
    sh = Image.new("L", (size, size), 0)
    sh.paste(m, (off, off + round(10 * k)))
    sh = sh.filter(ImageFilter.GaussianBlur(max(1, 12 * k))).point(lambda v: int(v * 0.3))
    canvas.paste(Image.new("RGBA", (size, size), (0, 0, 0, 255)), mask=sh)
    art.putalpha(ImageChops.multiply(art.split()[3], m))
    canvas.alpha_composite(art, (off, off))
    return canvas


# Flutter-side previews and desktop window icons
save(SRC.resize((512, 512), Image.LANCZOS), "assets/icons/new/preview.png")
save(rounded(SRC, 256), "assets/icons/new/window.png")

# macOS
MA = "macos/Runner/Assets.xcassets"
for px in (16, 32, 64, 128, 256, 512, 1024):
    save(mac(SRC, px), f"{MA}/AppIcon.appiconset/app_icon_{px}.png")
save(mac(SRC, 512), f"{MA}/IconNew.imageset/icon.png")

# iOS: flat, no alpha, the OS applies the mask
IA = "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for fn in os.listdir(IA):
    m = re.match(r"Icon-App-([\d.]+)x[\d.]+@(\d)x\.png", fn)
    if m:
        px = round(float(m.group(1)) * int(m.group(2)))
        flat(SRC, px).save(f"{IA}/{fn}")

# Windows
ico = rounded(SRC, 256)
for path in ("windows/runner/resources/app_icon.ico", "assets/app_icon.ico"):
    ico.save(path, sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
save(SRC.resize((512, 512), Image.LANCZOS), "assets/app_icon.png")

# Linux hicolor
for d in os.listdir("packaging/linux/icons/hicolor"):
    px = int(d.split("x")[0])
    p = f"packaging/linux/icons/hicolor/{d}/apps/com.sillygru.wispie.png"
    if os.path.exists(p):
        rounded(SRC, px).save(p)

# Android
R = "android/app/src/main/res"
dens = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
for d, f in dens.items():
    fg_px, leg_px = round(108 * f), round(48 * f)
    fg = LAYER.resize((fg_px, fg_px), Image.LANCZOS)
    save(fg, f"{R}/mipmap-{d}/ic_launcher_new_fg.png")
    # Themed icons read alpha only, so the dark eyes and mouth become holes.
    mono = Image.new("RGBA", fg.size, (255, 255, 255, 0))
    light = fg.convert("L").point(lambda v: min(255, max(0, (v - 40) * 2)))
    mono.putalpha(ImageChops.multiply(fg.split()[3], light))
    save(mono, f"{R}/mipmap-{d}/ic_launcher_new_mono.png")
    save(rounded(SRC, leg_px, 0.18), f"{R}/mipmap-{d}/ic_launcher_new.png")

# Splash: a 288 logical pixel canvas at 3x, seen through its middle 192 circle.
# The circle is cut here for every native splash. Android 12+ should cut it too,
# but some phones only cut a square, and the ghost then changed shape when
# StartupSplash took over.
parts = {p: Image.open(f"{ART}/splash_{p}.png").convert("RGBA") for p in ("body", "eyes")}
for p, art in parts.items():
    save(small(art), f"assets/splash/{p}.png")
ghost = Image.alpha_composite(parts["body"], parts["eyes"])
window = Image.new("L", ghost.size, 0)
window.paste(mask_rounded(576, 0.5), (144, 144))
ghost.putalpha(ImageChops.multiply(ghost.split()[3], window))
save(small(ghost), f"{R}/drawable-xxhdpi/splash_icon.png")
mark = ghost.crop((144, 144, 720, 720))
save(small(mark), f"{R}/drawable-xxhdpi/splash_mark.png")
folder = "ios/Runner/Assets.xcassets/SplashMark.imageset"
for scale in (2, 3):
    save(small(mark.resize((192 * scale, 192 * scale), Image.LANCZOS)), f"{folder}/SplashMark@{scale}x.png")
with open(f"{folder}/Contents.json", "w") as f:
    f.write('{\n  "images" : [\n'
            + ",\n".join(f'    {{ "filename" : "SplashMark@{x}x.png", "idiom" : "universal", "scale" : "{x}x" }}' for x in (2, 3))
            + '\n  ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n')
