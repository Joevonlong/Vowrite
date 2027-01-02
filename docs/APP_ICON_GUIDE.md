# Vowrite C2 artwork

[brand/app.svg](../brand/app.svg) is the original 1024 × 1024 C2 master
used by the source tree. Its SHA-256 is
`e9fcb4410cc7cfd26b5af4368dc355481e04dfe097c9ec62125e2649a2ed92d0`.
Keep the #171A20 dot and round stroke together on white. Do not recenter
the dot, change the stroke width or stretch either layer.

The [letter outlines](../brand/letters.svg) retain the original “owrite”
spacing and replace the old i accent with a round dot. In the wordmark,
C2 supplies the initial V. Use [ink](brand/wordmark.svg) on light backgrounds
and [white](brand/reverse.svg) on dark ones. The three READMEs use light and dark
WebP artwork in [media/github/](media/github/), including mobile variants. For an isolated transparent symbol use [ink](brand/mark.svg)
or [white](brand/mark-reverse.svg).

Verify existing assets with `scripts/check-brand.sh` from the root. Compare [the manifest](../brand/assets.sha256) before regenerating. Capture demos with the English interface and check the idle menu bar separately from recording status symbols.

## Regenerate on macOS

From the repository root with Xcode command line tools and Python 3.9:

```sh
python3 -m venv .build/brand-env
.build/brand-env/bin/pip install resvg-py==0.2.0 Pillow==11.3.0
.build/brand-env/bin/python scripts/export-brand.py
scripts/check-brand.sh
PATH="$PWD/.build/brand-env/bin:$PATH" scripts/check-brand.sh --rebuild
python3 scripts/check-website.py
```

- macOS scales both layers to 824 px on a transparent 1024 px canvas.
  Only the paper has rounded corners. The tracked ICNS is copied inside
  the app by both DMG packagers. The 16 pt idle menu template removes
  paper and crops to a 920-unit square. Active status symbols stay unchanged.
- iOS masks the opaque square. Dark and tinted appearances use a transparent
  foreground, with grayscale for tinting. The 96 px badge serves onboarding
  and the keyboard before Full Access. The touch icon is 180 px.
- The website uses the original SVG favicon, ICO and PNG fallbacks, and
  a 1200 × 630 wordmark card. Review the six protected image hashes in
  the website baseline separately. The exporter never updates that baseline.

Only app.svg and letters.svg are inputs. The exporter writes the other
artwork and brand/assets.sha256. The default check verifies the approved
master and committed outputs. The rebuild check compares an isolated
export against the manifest without changing the checkout.
