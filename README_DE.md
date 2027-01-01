<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/reverse.svg">
    <img src="docs/brand/wordmark.svg" alt="Vowrite" width="260">
  </picture>
</h1>

<p align="center">
  <strong>KI-Sprachtastatur für macOS & iOS</strong><br>
  Natürlich sprechen. Polierter Text an deinem Cursor.
</p>

<p align="center">
  <a href="https://github.com/Joevonlong/Vowrite/releases"><img src="https://img.shields.io/badge/release-v0.2.3.0-blue?style=flat-square" alt="Release"></a>
  <a href="https://github.com/Joevonlong/Vowrite/releases"><img src="https://img.shields.io/github/downloads/Joevonlong/Vowrite/total?style=flat-square" alt="Downloads"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Joevonlong/Vowrite?style=flat-square" alt="License"></a>
  <a href="https://github.com/Joevonlong/Vowrite/stargazers"><img src="https://img.shields.io/github/stars/Joevonlong/Vowrite?style=flat-square" alt="Stars"></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B%20%7C%20iOS%2017%2B-blue?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/swift-5.10%2B-orange?style=flat-square&logo=swift&logoColor=white" alt="Swift">
</p>

<p align="center">
  <a href="README.md">English</a> · <a href="README_CN.md">中文</a> · <a href="README_DE.md">Deutsch</a>
</p>

---

<p align="center">
  <code>🎤 Aufnahme</code> → <code>📝 Transkription</code> → <code>✨ Polieren</code> → <code>📋 Einfügen</code>
</p>

Vowrite ist eine schlanke macOS-Menüleisten-App (+ iOS-Tastatur), die deine Sprache in sauberen, polierten Text verwandelt — direkt an deiner Cursor-Position eingefügt. Unterstützt 20+ KI-Anbieter für Transkription und Textoptimierung.

Nicht mehr tippen. Einfach sprechen.

## ✨ Funktionen

| | Funktion | Beschreibung |
|---|----------|-------------|
| 🎤 | **Sprache-zu-Text** | Tastenkürzel drücken, sprechen, Text erscheint |
| ✨ | **KI-Polierung** | Entfernt Füllwörter, korrigiert Grammatik, setzt Satzzeichen |
| 🌍 | **Mehrsprachig** | Chinesisch, Englisch, gemischt und 36+ Sprachen via Deepgram |
| 📋 | **Intelligente Eingabe** | Text erscheint direkt an der Cursor-Position |
| 🎯 | **Überall einsetzbar** | Native Apps, Browser, Discord, VS Code und mehr |
| ⚡ | **Spekulatives LLM** | Vorwärmen der Verbindungen während der Aufnahme — spart ~200–500ms pro Diktat |
| 🔌 | **20+ Anbieter** | OpenAI, Groq, DeepSeek, Deepgram, Gemini, Claude, iFlytek, MLX Server und mehr |
| 🔑 | **Schlüsseltresor** | API-Keys pro Anbieter im macOS-Schlüsselbund — einmal eingeben, überall nutzen |
| 📝 | **Textersetzung** | Auto-Korrektur mit flexiblem Musterabgleich (nach STT + nach LLM) |
| 🧠 | **Auto-Wörterbuch** | Lernt aus deinen Korrekturen — fügt korrigierte Wörter automatisch hinzu |
| 🎨 | **Aufnahme-Indikator** | 5 eingebaute Voreinstellungen: Classic Bar, Orb Pulse, Ripple Ring, Spectrum Arc, Minimal Dot — plus 80 Voice-Bar-Effekte unter macOS *(Beta)* |
| 🔊 | **Klang-Feedback** | Akustische Signale für Start, Erfolg und Fehler |
| ⌨️ | **Eigenes Tastenkürzel** | Die macOS-Tastenkürzel fürs Diktat und Übersetzen unterscheiden sich je nach Version; siehe [Schnellstart](#einrichtung). |
| 📊 | **Verlauf & Statistik** | Vergangene Diktate durchsuchen, gesparte Zeit und Wörter-pro-Minute verfolgen |
| 📱 | **iOS-Tastatur** | Spracheingabe als systemweite Tastaturerweiterung |

## 🎨 Anpassung

Vowrite ist auf Anpassbarkeit ausgelegt:

- **[App-Icon](docs/APP_ICON_GUIDE.md)** — Logovorlage und Exportanleitung
- **[Aufnahme-Indikator](docs/THEME_GUIDE.md)** — 5 eingebaute Voreinstellungen, weitere folgen
- **[KI-Anbieter](docs/PROVIDER_GUIDE.md)** — Eigene Anbieter über `providers.json` hinzufügen

Vollständige Details im [Anpassungs-Leitfaden](docs/CUSTOMIZATION.md).

## 🚀 Schnellstart

### Download

Lade die neueste `.dmg` von [**Releases**](https://github.com/Joevonlong/Vowrite/releases) herunter. Die stabile Version ist **v0.2.3.0**.

Vowrite ist mit einem selbstsignierten Zertifikat signiert und wird nicht von Apple notarisiert. Unter macOS 14 beim ersten Mal per Rechtsklick **Öffnen** wählen. Ab macOS 15 umgeht Rechtsklick → Öffnen Gatekeeper nicht mehr: Öffne die App einmal, gehe dann zu **Systemeinstellungen → Datenschutz & Sicherheit** und klicke auf **Dennoch öffnen**. Danach startet sie normal.

#### Beta (v0.3.0.0-beta.3)

Die Beta liegt auf derselben [Releases](https://github.com/Joevonlong/Vowrite/releases)-Seite und ist als **Pre-release** markiert. Sie ist nicht der Standard-Download — wähle sie dort nur, wenn du sie ausprobieren möchtest. Neu in der Beta:

Unter macOS sind in v0.3.0.0-beta.3 `⌃⇧Space` fürs Diktat und `⌃⌥⇧Space` zum Übersetzen voreingestellt. Bei der Installation von beta.3 über v0.2.3.0 bleiben gespeicherte eigene Tastenkürzel erhalten; Beta-Defaults gelten nur, wenn für das jeweilige Kürzel kein eigener Wert gespeichert ist.

- 80 eingebaute Voice-Bar-Effekte für den Aufnahme-Indikator, zusätzlich zu den fünf bisherigen Stilen
- Neues adaptives einfarbiges Menüleisten-Logo und eine kompaktere Aufnahmeleiste
- Fix: Fehlt die macOS-Bedienungshilfen-Berechtigung, wird ein fehlgeschlagenes Einfügen jetzt gemeldet (der Text bleibt im Verlauf), statt stillschweigend als Erfolg zu gelten

**Hinweis zum Upgrade:** Die Beta ist mit einer neuen Code-Signing-Identität und einem neuen Sparkle-Update-Schlüssel signiert. Vowrite 0.2.3.0 und älter können sich nicht automatisch darauf aktualisieren — lade sie einmalig manuell von der Releases-Seite herunter. Danach fragt macOS erneut nach der Mikrofon- und Bedienungshilfen-Berechtigung. Spätere Updates werden automatisch installiert.

### Aus dem Quellcode bauen

```bash
git clone https://github.com/Joevonlong/Vowrite.git
cd Vowrite/VowriteMac
swift build        # nur kompilieren
./build.sh         # kompilieren, signieren und starten
```

#### iOS

Öffne `VowriteIOS/VowriteIOS.xcodeproj` in Xcode. Das Projekt legt kein Entwicklungsteam mehr fest: Wähle unter **Signing & Capabilities** dein eigenes Team für beide Targets `VowriteIOS` und `VowriteKeyboard`. Meldet Xcode, dass eine Bundle-ID nicht verfügbar ist, ändere `com.vowrite.ios` und `com.vowrite.ios.keyboard` in Kennungen, die dir gehören — die Tastatur-ID muss dabei eine Unter-ID der App-ID bleiben (zum Beispiel `com.example.vowrite` und `com.example.vowrite.keyboard`). Wenn du die Bundle-IDs änderst, ersetze auch die App Group `group.com.vowrite.shared`, die auf das ursprüngliche Team registriert ist, durch eine eigene (zum Beispiel `group.com.example.vowrite`), und zwar an allen drei Stellen: `VowriteIOS/Entitlements/VowriteIOS.entitlements`, `VowriteKeyboard/Entitlements/VowriteKeyboard.entitlements` und `appGroupID` in `VowriteKit/Sources/VowriteKit/Config/VowriteStorage.swift`.

### Einrichtung

1. Starte Vowrite — es erscheint als 🎤 in der Menüleiste
2. Öffne **Einstellungen** → wähle eine Voreinstellung oder gib deine API-Keys ein (⭐ empfohlen: [Groq](https://console.groq.com/keys) STT + [DeepSeek](https://platform.deepseek.com/api_keys) Polish)
3. Erteile **Mikrofon**- und **Bedienungshilfen**-Berechtigungen
4. Stabile v0.2.3.0: `⌥ Leertaste` startet das Diktat; `⌥⇧Leertaste` startet die Übersetzung. Beta v0.3.0.0-beta.3: `⌃⇧Space` startet das Diktat; `⌃⌥⇧Space` startet die Übersetzung. Beide Aufnahmen stoppst du mit der Diktat-Tastenkombination. Beide Tastenkombinationen lassen sich unter Settings → General → Keyboard Shortcuts ändern.
5. Text wird automatisch an der Cursor-Position eingefügt ✨

## 🔌 Unterstützte Anbieter

### STT (Sprache-zu-Text)

| Anbieter | Modell | Protokoll | Hinweis |
|----------|--------|-----------|---------|
| **⭐ Groq** | whisper-large-v3-turbo | OpenAI-kompatibel | Schnell, kostenloser Tarif |
| **OpenAI** | whisper-1, gpt-4o-transcribe | OpenAI | Offiziell |
| **Deepgram** | Nova-3, Nova-2 | Nativ (Token-Auth + Binär) | 36+ Sprachen |
| **Volcengine** | — | OpenAI-kompatibel | ByteDance |
| **Qwen** | — | OpenAI-kompatibel | Alibaba Cloud |
| **SiliconFlow** | SenseVoice | OpenAI-kompatibel | Chinesisch-optimiert |
| **iFlytek** | — | WebSocket (HMAC-SHA256) | 23 chinesische Dialekte |
| **Sherpa** | — | Offline (sherpa-onnx) | Vollständig auf dem Gerät (Gerüst) |
| **Benutzerdefiniert** | konfigurierbar | OpenAI-kompatibel | Jeder Endpunkt |

### Polish (Textoptimierung)

| Anbieter | Standard-Modell | Hinweis |
|----------|----------------|---------|
| **⭐ DeepSeek** | deepseek-chat | Kosteneffizient |
| **OpenAI** | gpt-4o-mini | All-in-One |
| **Gemini** | gemini-2.0-flash | Google |
| **Claude** | claude-sonnet | Anthropic-native API |
| **Zhipu GLM** | glm-4-flash | OpenAI-kompatibel |
| **Groq** | llama-3.1-8b | Schnelle Inferenz |
| **Kimi** | kimi-k2.5 | Moonshot |
| **MiniMax** | MiniMax-Text-02 | — |
| **Volcengine** | — | ByteDance |
| **Qwen** | — | Alibaba Cloud |
| **SiliconFlow** | Qwen/DeepSeek/GLM | Multi-Modell |
| **Ollama** | Lokale Modelle | 100% offline |
| **MLX Server** | Lokale Modelle | Apple Silicon nativ, kein API-Key |
| **OpenRouter** | gpt-4o-mini | Multi-Modell-Gateway |
| **Together AI** | Llama-3.1-8B | Open-Source-Modelle |
| **Benutzerdefiniert** | konfigurierbar | Jeder OpenAI-kompatible Endpunkt |

## 🔧 Funktionsweise

```
Sprache → STT-Anbieter → KI-Polierung → Cursor-Einfügung
```

**Spekulative Pipeline:** Verbindungen werden während der Aufnahme vorgewärmt und STT-Anfragen vorgebaut — polierter Text erscheint ~200–500ms schneller als bei sequentieller Verarbeitung.

**Texteinfügung** nutzt Zwischenablage + simuliertes Cmd+V via CGEvent und funktioniert zuverlässig in allen Apps, einschließlich Electron (Discord, VS Code, Slack).

## 📁 Projektstruktur

```
Vowrite/
├── VowriteKit/                 # Gemeinsame Kernbibliothek (macOS + iOS)
│   └── Sources/VowriteKit/
│       ├── Audio/              # Mikrofonaufnahme (AVAudioEngine)
│       ├── Services/           # STT-Adapter, KI-Polish, Verbindungstest
│       ├── Config/             # providers.json-Registry, API-Konfiguration, Voreinstellungen, Schlüsseltresor
│       ├── Engine/             # DictationEngine — plattformübergreifender Orchestrator
│       ├── Models/             # SwiftData-Modelle (DictationRecord, Mode, Replacement, etc.)
│       ├── Protocols/          # Plattformabstraktionen (TextOutput, Permissions, etc.)
│       └── Replacement/        # ReplacementManager, flexibler Musterabgleich, Auto-Lernen
├── VowriteMac/                 # macOS-App (Menüleiste + Einstellungsfenster)
│   └── Sources/
│       ├── App/                # App-Lebenszyklus, Zustand, Fensterverwaltung
│       ├── Platform/           # macOS-spezifisch: Hotkeys, Texteinfügung, Overlay, Sparkle
│       └── Views/              # SwiftUI-Views (Einstellungen, Verlauf, Onboarding, etc.)
├── VowriteIOS/                 # iOS-App (Tab-basierte UI)
│   └── Sources/
│       ├── App/                # App-Lebenszyklus, Zustand
│       ├── Platform/           # iOS-spezifisch: Zwischenablage-Ausgabe, Haptik, Berechtigungen
│       └── Views/              # SwiftUI-Views (Home, Aufnahme, Einstellungen, etc.)
├── VowriteKeyboard/            # iOS-Tastaturerweiterung
└── docs/                       # Website (GitHub Pages → vowrite.com)
```

## 📋 Voraussetzungen

### macOS
- macOS 14.0 (Sonoma) oder neuer
- API-Schlüssel eines unterstützten Anbieters
- Mikrofon-Berechtigung
- Bedienungshilfen-Berechtigung *(empfohlen, für Cursor-Einfügung)*

### iOS
- iOS 17.0 oder neuer
- API-Schlüssel eines unterstützten Anbieters
- Mikrofon-Berechtigung

## 🤖 Für KI-Agenten

Dieser Abschnitt richtet sich an KI/LLM-Agenten (Claude Code, Cursor, Copilot, etc.), die an dieser Codebasis arbeiten.

### Schnellstart

```bash
git clone https://github.com/Joevonlong/Vowrite.git
cd Vowrite/VowriteMac
swift build
```

### Zuerst lesen

- **`CONTRIBUTING.md`** — Beitragsworkflow, Commit-Format und Branch-Modell
- **`DEV_GUIDE.md`** — Build-, Deploy- und Anbieter-Implementierungsdetails
- **`docs/PROVIDER_GUIDE.md`** — Vertrag der Anbieter-Registry
- **`CHANGELOG.md`** — Release-Historie

### Tests ausführen

```bash
ops/scripts/test.sh
```

`ops/scripts/test.sh` führt VowriteKit-Unit-Tests sowie Build-, Qualitäts-, Sicherheits-, Bundle- und Parity-Prüfungen aus.

### Modul-Übersicht

| Modul | Funktion |
|-------|----------|
| `VowriteKit/Audio/` | Mikrofonaufnahme via AVAudioEngine → temporäre .m4a |
| `VowriteKit/Services/` | STT-Adapter (OpenAI, Deepgram, iFlytek, etc.) + AIPolishService (Streaming-GPT) |
| `VowriteKit/Config/` | `providers.json`-Registry, `APIProvider`, `ProviderRegistry`, Voreinstellungen, Schlüsseltresor |
| `VowriteKit/Engine/` | `DictationEngine` — plattformübergreifender Orchestrator (Aufnahme → Transkription → Polish → Ausgabe) |
| `VowriteKit/Models/` | SwiftData- und Domänenmodelle wie `DictationRecord`, `Mode` und `OutputStyle` |
| `VowriteKit/Config/ReplacementManager.swift` | Textersetzungsregeln, flexibler Abgleich und Auto-Lernen |
| `VowriteMac/Platform/` | macOS-spezifisch: `HotkeyManager` (Carbon), `TextInjector` (CGEvent), `MacOverlayController`, Sparkle |
| `VowriteIOS/` | iOS-Container-App |
| `VowriteKeyboard/` | iOS-Tastaturerweiterung |

### Neuen Anbieter hinzufügen

1. Registry-Eintrag sowie `APIProvider`-Case und `providerID`-Zuordnung hinzufügen
2. Für OpenAI-kompatibles STT zuerst den Multipart-Vertrag von `/audio/transcriptions` verifizieren
3. Für ein eigenes Protokoll einen `STTAdapter` unter `VowriteKit/Sources/VowriteKit/Services/Adapters/` hinzufügen und seine ID in `WhisperService` registrieren

**Vollständige Referenz in [`docs/PROVIDER_GUIDE.md`](docs/PROVIDER_GUIDE.md)** — Feld-Schema, Auth-Stile, vollständige Beispiele und Adapter-Referenzimplementierungen.

### Neuen STT-Adapter hinzufügen

1. Neue Datei in `VowriteKit/Sources/VowriteKit/Services/Adapters/` erstellen (z.B. `MySTTAdapter.swift`)
2. Das aktuelle `STTAdapter`-Protokoll mit Modell-, Sprach-, Prompt-, Key-, Base-URL- und Provider-Eingaben implementieren
3. Adapter im STT-Router (`WhisperService`) registrieren

### Release-Prozess

```bash
ops/scripts/release.sh v0.2.3.0 "Kurze Beschreibung"
scripts/publish-release.sh --tag v0.2.3.0
```

Das Release-Skript erledigt nur die lokale Vorbereitung: macOS-Changelog-Übernahme → Versionssprung (`Info.plist` + `Version.swift`) → Release-Build → DMG-Paketierung/Signierung → Appcast → Git-Commit/Tag → festgelegte Veröffentlichungsabsicht. Nach ausdrücklicher Freigabe veröffentlicht `publish-release.sh` atomar den festgelegten `main` samt Tag und erstellt bzw. setzt das passende GitHub-Release fort. Die Pipeline erstellt keine iOS-Version.

### Konventionen

- **Commits:** `<type>: <description>` — Typen: feat, fix, docs, refactor, chore, security, style, test
- **Branches:** `main` für Releases; `feature/F-{ID}-{slug}` für Feature-Arbeit
- **Versionierung:** 4-Segment `MAJOR.MINOR.PATCH.BUILD`
- **Abhängigkeiten:** `VowriteKit` hat keine externen Abhängigkeiten; die macOS-App nutzt Sparkle für Auto-Updates

## 🗺️ Roadmap

Siehe die [vollständige Roadmap](ops/ROADMAP.md).

## 📝 Änderungsprotokoll

Siehe [CHANGELOG.md](CHANGELOG.md) oder [GitHub Releases](https://github.com/Joevonlong/Vowrite/releases).

## 🤝 Mitwirken

Beiträge sind willkommen! Bitte [erstelle zuerst ein Issue](https://github.com/Joevonlong/Vowrite/issues), um deine geplanten Änderungen zu besprechen.

## 📄 Lizenz

[MIT](LICENSE)

---

<p align="center">
  Made with 🎤 by <a href="https://github.com/Joevonlong">Joe Long</a>
</p>
