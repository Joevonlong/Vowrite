# Vowrite website

The public site is a static GitHub Pages site served from `docs/`, with the domain in `CNAME`. There is no frontend build step. Serve this directory over HTTP and open `index.html`. The homepage explains the product through six prominent features; `pricing.html` is the independent usage and historical provider-reference page.

## Design and content contract

The September 2026 implementation follows the supplied Open Design website (project `1a6dbee0-49b7-409a-bdeb-b44b26eb7e64`): neutral surfaces, orange accents, system fonts, 1200px layout, shared navigation, interactive voice examples, and progressive detail. The owner's subsequent consolidation request replaces repeated Apps, Translate and Why pages with one clear homepage. Dictation, refinement, contextual writing, translation, platforms and provider choice are visible without opening a disclosure. Four translation examples and the Mac/iOS controls are directly visible. Large platform cards distinguish the downloadable Mac app from iOS source builds. Unique installation, language, architecture and comparison details remain in their corresponding sections.

`website-assets/design-source.json` fingerprints the input design. `website-assets/content-baseline.json` pins the original product commit, content keys, text, language dictionaries, table cells, commands, links, examples and protected asset checksums. `website-assets/fact-corrections.json` records reviewed replacement copy in English, Chinese and German. No original translation keys are deleted.

`website-assets/content-consolidation.json` records the current information architecture, every old route/anchor destination and each merged duplicate's original text, reason and surviving section. Original content is either preserved/corrected at its canonical destination or explicitly accounted for as a merged duplicate. Duplicate heroes, summary feature cards, short FAQs and marketing calls to action do not remain as hidden second copies. `apps.html`, `translate.html`, `why.html` and `demo.html` are small compatibility entries with query-preserving redirects and usable no-JavaScript links.

`pricing.html` follows the design's Usage page (version 4): a free-app / usage-billing split, a two-step provider example (recognition, optional refinement) with three presets, a setup sequence, a cost FAQ, official rate links, the historical reference and a closing download call. Its page-scoped `website-assets/usage.css` is byte-identical to the design; `website-assets/usage.js` keeps the design's interaction and three-language copy with product corrections: recognition options are cloud providers only (bundled Sherpa is unavailable), the local preset uses cloud recognition plus Ollama refinement, and setup points to the app's API Keys page. The example never asks for credentials or calls a service. The design's per-month usage estimate was removed by the owner and is not reintroduced.

Two pricing tables retain **all 77 original data rows**, including every model, value and note, as explicitly labeled **historical reference**, not current quotes. The English source tables are identified as English in every site language. The archived monthly examples sit in their own nested disclosure. Current billing links are presented separately. They must not be promoted to current offers without a fresh per-provider review.

## Shared components

| Component | Reference / use | States and behavior |
| --- | --- | --- |
| Navigation / language | Every page header | Responsive menu; keyboard selection, Escape, focus return; persistent en/zh/de with storage-failure fallback |
| Desktop voice example | `index.html#live-demo` | Notes/email/chat; six stages; play/pause/next/replay; real clipboard result or manual fallback; no recording or API call |
| Feature index | `#features` | Six direct links to the main sections; wraps on small screens |
| Feature example | `#dictation`, `#cleanup`, `#expression`, `#translation` | Dictation, refinement, formats and four original translation pairs using declared preset data |
| Platform cards | `#platforms` | Mac download / iOS source status, requirements, device controls and native installation disclosures |
| Provider example | `#configuration` | Validated choices and an empty-selection message; no credentials or real account changes |
| Usage combination | `pricing.html#usage-providers` | Presets and independent selects; controls stay disabled without JavaScript; summary, provider icon and polite live announcement update together |
| Full-detail disclosure | `.hc-details`, pricing `.va-history` | Native keyboard-operable details; original deep links open ancestor panels |
| Comparison / provider table | `.compare-table-wrap`, `.table-wrap` | Full row/column preservation; localized captions; table-local scrolling and focus |
| Fact note | `.site-fact-note` | Shared note treatment for processing scope, dates and official sources |
| Installation command | `.site-copy` with `pre` or `.download-note` | Copies only the command; announces success or selects text for manual copying |

The shared stylesheet retains the reference cascade in one `style.css`. Original branding and release assets stay in their original paths. The fact corrections cover unavailable Sherpa recognition, local text-only providers, latency, cloud data flow, authentication, device-local settings, installation, actual shortcut handling and sourced competitor capabilities. They do not imply a new native-app release or live provider validation.

## Demo media

Rendered in the separate Vowrite-Media studio and copied unchanged into `media/<ID>/` with the studio's file names; each file's sha256 must match the studio's `exports/media.lock.json`, and only entries marked `final` and `release_ok` are embedded. Every site video is under 6 MB and ships as WebM plus MP4 with its 1280-wide WebP poster; the studio's other poster sizes are not copied because no page uses them. `T-01` (the 176-second walkthrough, 9.7 MB MP4, over the 6 MB loop budget because it is a long-form player video that loads only on play) has its own "Watch the walkthrough" section. `M-01.zh` is the Chinese-narrated cut of the overview: `website-assets/media.js` swaps the overview player to it, with its poster and captions, when the page language is Chinese. The three vertical V-series cuts (V-01 to V-03) appear in the homepage "Short clips" row: 9:16, muted with player controls, `preload="none"`, and no autoplay, so they load only when played. Their captions and aria-labels are translated in `i18n.js` (`media.clips.*`) and `website-assets/media.js`.

| ID | Where | Behavior |
| --- | --- | --- |
| H-01 | Homepage hero | Muted autoplay loop; poster only under `prefers-reduced-motion` |
| M-01 | `#overview` ("Watch the overview") | Click to play with sound and controls; English and Chinese captions, chosen by page language |
| L-01, L-02, L-03, L-04, L-05, L-06 | Dictation, Refine, Your style, Translate, Platforms, Your AI | Silent loops that load and play only when scrolled into view |
| I-01-wide | iOS platform card | Click to play with sound; the iOS source-build wording is unchanged |

`website-assets/media.js` pauses loops outside the viewport, keeps them still under reduced motion, translates the videos' accessible names and switches the caption track with the language menu. `README.md` shows the H-01 animated WebP linked to vowrite.com and links to the overview on the site, because GitHub does not play repository-relative MP4 files.

## Default shortcuts

Copy uses Control+Shift+Space (⌃⇧Space) to dictate and Control+Option+Shift+Space (⌃⌥⇧Space) to translate; Option+Space collided with the Claude desktop app. The strings live in `i18n.js` (en, zh, de), the page HTML, the demo scripts and `fact-corrections.json`, which pins the reviewed replacement text for every baseline key that named the old shortcuts. The site goes live only after the release that ships the new defaults.

## Validation

From the product root:

```sh
python3 scripts/check-website.py
python3 -m http.server 8767 --bind 127.0.0.1 --directory docs
```

With Playwright and axe-core available to Node (discovered automatically, or set `WEBSITE_NODE_PATH`), the wrapper serves `docs/` and runs the suite:

```sh
scripts/check-website-browser.sh                   # matrix, axe, interactions and motion
scripts/check-website-browser.sh --interactions    # interactions and motion only
scripts/check-website-browser.sh --links           # every external link on both pages
scripts/check-website-browser.sh --design "<Open Design project>/website"   # side-by-side screenshots
scripts/check-website-browser.sh --serve           # local preview
scripts/check-website-browser.sh --remote https://vowrite.com --live   # after deployment: routes + byte parity
scripts/check-website-browser.sh --remote https://vowrite.com          # full suite against the deployed site
```

The browser check covers both canonical pages, en/zh/de, widths 375/600/768/1024/1440, light/dark, expanded content, 200% zoom, accessibility, keyboard/click interactions, clipboard rejection, four original translation pairs, visible main features, reduced motion and normal motion (demo playback and typing, pause/resume/replay, translation carousel, refine transition, menu and disclosure animations), the Usage presets and provider selects, disabled JavaScript, blocked storage, failed script loading, and WebKit. It also follows all declared legacy routes/anchors, checks query and language persistence, and exercises fallback links without JavaScript. Reports and screenshots go to the evidence directory. The static check verifies the original content and deduplication ledger, all local links/fragments/assets, exact historical table cells, translations, commands and protected assets. Native platform parity is unchanged and can be checked with `scripts/check-parity.sh`.

## Publication and rollback

The website-only change does not alter app versions, appcasts, CNAME, robots, icons or native code. Each GitHub Pages publication needs explicit authorization and a deployed-route check (`--remote … --live`), including extensionless `/why`, `/apps`, `/translate` and `/pricing` and byte parity of every served file with `docs/`; a local static server does not prove remote routing. The first three routes now resolve to the homepage's corresponding section. Compatibility pages use `noindex,follow` and canonical homepage section URLs so they do not create duplicate content.

Rollback through a normal repository task that restores website files from the pinned product baseline; keep any unrelated later changes. Do not reset shared history or modify release feeds to undo a website change.
