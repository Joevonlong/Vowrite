# Vowrite identity

Joe approved **Vowrite-01** on 2026-12-28. The source is the round-two
`Vowrite.svg` board, SHA-256
`6b77ca6b6cee589a9640487f38577e1361a9db40b157b6525e4a4c052183ad14`.
Only the selected artwork is included. Edit the paths in [brand](../brand/).

| Master | Source and use |
| --- | --- |
| [app](../brand/app.svg) | `app-01`, ink #191f37, cream #fffaee, coral #ff7960 |
| [wordmark](../brand/wordmark.svg) | `wordmark-01`, #1c1c25 and #ed5537 on light surfaces |
| [reverse](../brand/reverse.svg) | `reverse-01`, white and #ff8066 on dark surfaces |
| [mono](../brand/mono.svg) | Independent `mono-01`, 14-unit round stroke and larger bubble in #1c1c25 |

Board placement and labels were removed. The wordmarks preserve the outlined
letters, spacing and speech-bubble dot. Never typeset a substitute or add an
extra V. Use these [transparent marks](brand/) on contrasting surfaces.

## Export on macOS

From the repository root with Xcode command line tools and Python 3.9:

```sh
python3 -m venv .build/brand-env
.build/brand-env/bin/pip install resvg-py==0.2.0 Pillow==11.3.0
.build/brand-env/bin/python scripts/export-brand.py
scripts/check-brand.sh
PATH="$PWD/.build/brand-env/bin:$PATH" scripts/check-brand.sh --rebuild
```

- macOS uses the board silhouette centered in an 824 px square on a transparent
  1024 px canvas. The existing generate-icon.sh packs the PNG into the tracked
  app bundle with iconutil. Both local app and DMG packaging use that bundle.
  The 16 pt menu template crops mono-01 to `-7 -9 114 114` after the original
  group transform. Color variants always derive from app-01. Active states retain the mic,
  ellipsis and error symbols.
- iOS uses an opaque full square and lets the system mask the corners. The dark
  appearance uses a transparent foreground and the tinted version uses gray
  values. The touch icon uses the standard full square at 180 px.
- The web favicon and PNGs keep the approved outline without Mac padding.
  The 1200 × 630 share card uses the reverse wordmark on ink. Shared assets
  serve all three locales. Original design fingerprints and historical
  releases remain archival inputs.

The default check reads the committed files and their SHA-256 manifest.
`--rebuild` also exports into a temporary directory, compares the complete
regenerated manifest and leaves the checkout unchanged. A missing menu PNG
would otherwise silently fall back to the microphone symbol.
