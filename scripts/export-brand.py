"""Generate Vowrite-01 assets on macOS. See docs/APP_ICON_GUIDE.md."""
import hashlib
import io
import json
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

from PIL import Image
import resvg_py

ROOT = Path(__file__).resolve().parents[1]
MASTER = ROOT / "brand"
WEB = ROOT / "docs"
MAC = ROOT / "VowriteMac"
IOS = ROOT / "VowriteIOS/Assets.xcassets/AppIcon.appiconset"
KIT = ROOT / "VowriteKit/Sources/VowriteKit/Resources/Brand"
outputs = set(MASTER.glob("*.svg"))
ET.register_namespace("", "http://www.w3.org/2000/svg")


def read(name):
    return ET.parse(MASTER / f"{name}.svg").getroot()


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    outputs.add(path)


def vector(path, root):
    save(path, ET.tostring(root, encoding="utf-8") + b"\n")


def raster(root, size):
    root.set("width", str(size))
    root.set("height", str(size))
    png = resvg_py.svg_to_bytes(svg_string=ET.tostring(root, encoding="unicode"),
                                skip_system_fonts=True)
    return Image.open(io.BytesIO(bytes(png))).convert("RGBA")


def png(path, image):
    data = io.BytesIO()
    image.save(data, format="PNG")
    save(path, data.getvalue())


def foreground(v, bubble):
    root = read("app")
    del root[0]  # Omit only the background, retaining both original color paths.
    root[0].set("fill", v)
    root[1].set("fill", bubble)
    return root


app = read("app")
mono = read("mono")
stroke, bubble = mono[0]
assert stroke.get("stroke-width") == "14" and stroke.get("stroke-linecap") == "round"
assert bubble.get("fill") == stroke.get("stroke")
ink, cream, coral = (p.get("fill") for p in app)
for name in ("wordmark", "reverse", "mono"):
    vector(WEB / f"brand/{name}.svg", read(name))
vector(WEB / "brand/mark.svg", foreground(ink, read("wordmark")[0][0][1].get("fill")))
vector(WEB / "brand/mark-reverse.svg", foreground(cream, coral))
vector(WEB / "favicon.svg", app)
for n in (64, 128, 256):
    png(WEB / f"app-icon-{n}.png", raster(app, n))
ico = io.BytesIO()
raster(app, 64).save(ico, format="ICO", sizes=[(16, 16), (32, 32), (48, 48), (64, 64)])
save(WEB / "favicon.ico", ico.getvalue())

card = Image.new("RGB", (1200, 630), ink)
word = read("reverse")
word.set("width", "794")
word.set("height", "176")
logo = Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(
    svg_string=ET.tostring(word, encoding="unicode"), skip_system_fonts=True))))
card.paste(logo, (203, 227), logo)
png(WEB / "og-image.png", card)

mac = read("app")
mac.set("viewBox", "0 0 1024 1024")
for path in mac:
    path.set("transform", "translate(100 100) scale(8.24)")
vector(MAC / "Resources/AppIcon-source.svg", mac)
png(MAC / "Resources/AppIcon-source.png", raster(mac, 1024))
icns = MAC / "Vowrite.app/Contents/Resources/AppIcon.icns"
icns.parent.mkdir(parents=True, exist_ok=True)
subprocess.run([MAC / "scripts/generate-icon.sh"], check=True)
outputs.add(icns)
# mono-01 includes its own translate/scale. Allow for the round end caps.
mono.set("viewBox", "-7 -9 114 114")
png(KIT / "VowriteTemplate.png", raster(mono, 64))
png(KIT / "VowriteBadge.png", raster(app, 96))

images = []
for appearance, icon in [("", foreground(cream, coral)), ("dark", foreground(cream, coral)),
                         ("tinted", foreground("#ffffff", "#aaaaaa"))]:
    filename = f"AppIcon{appearance.title()}.png"
    entry = dict(filename=filename, idiom="universal", platform="ios", size="1024x1024")
    image = raster(icon, 1024)
    if appearance:
        entry["appearances"] = [dict(appearance="luminosity", value=appearance)]
    else:
        square = Image.new("RGB", image.size, ink)
        square.paste(image, mask=image)
        image = square
        png(WEB / "apple-touch-icon.png", square.resize((180, 180), Image.Resampling.LANCZOS))
    png(IOS / filename, image)
    images.append(entry)
catalog = dict(images=images, info=dict(author="xcode", version=1))
save(IOS / "Contents.json", (json.dumps(catalog, indent=2) + "\n").encode())
manifest = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(ROOT)}\n"
                   for p in sorted(outputs))
(MASTER / "assets.sha256").write_text(manifest)
