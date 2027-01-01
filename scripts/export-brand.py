"""Generate C2 assets on macOS. See docs/APP_ICON_GUIDE.md."""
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


def foreground(color):
    root = read("app")
    del root[0]  # paper
    stroke, dot = root[0]
    stroke.set("stroke", color)
    dot.set("fill", color)
    return root


def wordmark(color):
    root = ET.Element("svg", viewBox="52 4 397 88")
    # Keep the original letter outlines in place and use C2 as the initial V.
    initial = ET.SubElement(root, "g", transform="translate(45 10) scale(.09)")
    initial.append(foreground(color)[0])
    letters = read("letters")[0]
    letters.set("fill", color)
    root.append(letters)
    return root


app = read("app")
ink = app[1][0].get("stroke")
white = app[0][0].get("fill")
mono = foreground("#000000")
for name, art in (("wordmark", wordmark(ink)), ("reverse", wordmark(white)), ("mono", mono)):
    vector(MASTER / f"{name}.svg", art)
    vector(WEB / f"brand/{name}.svg", art)
vector(WEB / "brand/mark.svg", foreground(ink))
vector(WEB / "brand/mark-reverse.svg", foreground(white))
save(WEB / "favicon.svg", (MASTER / "app.svg").read_bytes())
for n in (64, 128, 256):
    png(WEB / f"app-icon-{n}.png", raster(app, n))
ico = io.BytesIO()
raster(app, 64).save(ico, format="ICO", sizes=[(16, 16), (32, 32), (48, 48), (64, 64)])
save(WEB / "favicon.ico", ico.getvalue())

card = Image.new("RGB", (1200, 630), white)
word = wordmark(ink)
word.set("width", "794")
word.set("height", "176")
logo = Image.open(io.BytesIO(bytes(resvg_py.svg_to_bytes(
    svg_string=ET.tostring(word, encoding="unicode"), skip_system_fonts=True))))
card.paste(logo, (203, 227), logo)
png(WEB / "og-image.png", card)

mac = read("app")
# Only the white tile receives a corner radius. Scale both layers together.
mac[0][0].set("rx", "224")
frame = ET.Element("g", transform="translate(100 100) scale(0.8046875)")
frame.extend(mac)
mac[:] = [frame]
vector(MAC / "Resources/AppIcon-source.svg", mac)
png(MAC / "Resources/AppIcon-source.png", raster(mac, 1024))
icns = MAC / "Vowrite.app/Contents/Resources/AppIcon.icns"
icns.parent.mkdir(parents=True, exist_ok=True)
subprocess.run([MAC / "scripts/generate-icon.sh"], check=True)
outputs.add(icns)
mono.set("viewBox", "54 50 920 920")
png(KIT / "VowriteTemplate.png", raster(mono, 64))
png(KIT / "VowriteBadge.png", raster(app, 96))

images = []
for appearance, icon in [("", app), ("dark", foreground(white)),
                         ("tinted", foreground("#ffffff"))]:
    filename = f"AppIcon{appearance.title()}.png"
    entry = dict(filename=filename, idiom="universal", platform="ios", size="1024x1024")
    image = raster(icon, 1024)
    if appearance:
        entry["appearances"] = [dict(appearance="luminosity", value=appearance)]
        if appearance == "tinted":
            image = image.convert("LA")
    else:
        image = image.convert("RGB")
        png(WEB / "apple-touch-icon.png", image.resize((180, 180), Image.Resampling.LANCZOS))
    png(IOS / filename, image)
    images.append(entry)
catalog = dict(images=images, info=dict(author="xcode", version=1))
save(IOS / "Contents.json", (json.dumps(catalog, indent=2) + "\n").encode())
manifest = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(ROOT)}\n"
                   for p in sorted(outputs))
(MASTER / "assets.sha256").write_text(manifest)
