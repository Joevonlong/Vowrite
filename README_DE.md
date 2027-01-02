<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/hero-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/hero-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/hero-dark.webp">
  <img src="docs/media/github/hero-light.webp" alt="Vowrite setzt die korrigierte Uhrzeit in die Nachricht ein." width="1400">
</picture>

<p align="center"><a href="https://github.com/Joevonlong/Vowrite/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/download-dark.webp"><img src="docs/media/github/download-light.webp" width="160" alt="Für Mac laden"></picture></a> <a href="https://vowrite.com/de-index"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/github/site-dark.webp"><img src="docs/media/github/site-light.webp" width="88" alt="Website"></picture></a></p>

<p align="center"><strong>Auf Mac und iPhone diktieren und übersetzen. Kostenlos und quelloffen.</strong></p>

<p align="center"><a href="README.md">English</a> · <a href="README_CN.md">中文</a> · <a href="README_DE.md">Deutsch</a></p>

### Vom Diktat zum Entwurf

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/features-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/features-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/features-dark.webp">
  <img src="docs/media/github/features-light.webp" alt="Uhrzeit korrigieren, E-Mails schreiben, übersetzen, Szenarien wechseln, Modelle wählen und Namen speichern." width="1400">
</picture>

„Um sieben … nein, um halb acht.“ Korrigiere dich beim Sprechen, diktiere E-Mails oder übersetze. Wähle Szenarien und Modelle und speichere Namen im Wörterbuch.

### Auf Chinesisch sprechen, auf Englisch antworten

<picture>
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-mobile-dark.webp">
  <source media="(max-width: 600px) and (prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-mobile-light.webp">
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/translate-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/translate-mobile-light.webp">
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/media/github/guide-dark.webp">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/github/guide-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/translate-dark.webp">
  <img src="docs/media/github/translate-light.webp" alt="Mikrofon halten, nach oben wischen und loslassen, um den englischen Text einzufügen." width="1400">
</picture>

Halte auf dem iPhone das Mikrofon gedrückt, wische nach oben und lass los. Prüfe vor dem Senden die Übersetzung von „Morgen bin ich ab sechs zu Hause“.

### Modelle selbst wählen

<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="docs/media/github/numbers-mobile-dark.webp">
  <source media="(max-width: 600px)" srcset="docs/media/github/numbers-mobile-light.webp">
  <source media="(prefers-color-scheme: dark)" srcset="docs/media/github/numbers-dark.webp">
  <img src="docs/media/github/numbers-light.webp" alt="Zielsprachen, Cloud-Anbieter und Modellvoreinstellungen für beide Plattformen zusammen." width="1400">
</picture>

Beide Plattformen zusammen bieten 18 Zielsprachen, 19 Cloud-Anbieter und 45 Modellvoreinstellungen.

<details>
<summary><strong>Mac installieren oder aktualisieren · API-Schlüssel</strong></summary>

Apple-Chip, macOS 14+. Wähle unter [Releases](https://github.com/Joevonlong/Vowrite/releases) die Testversion v0.3.0.0-beta.4 mit dem Hinweis **Pre-release** statt **Latest**. Öffne die DMG-Datei und ziehe Vowrite in den Ordner Programme. Vowrite ist mit einer Developer ID signiert und von Apple notarisiert. Öffne die App im Ordner Programme.

**Alle älteren Versionen, auch v0.3.0.0-beta.3** — Die Signatur hat sich geändert. Gib API-Schlüssel erneut ein oder melde dich neu an. Erlaube auf Nachfrage wieder Mikrofonzugriff und Bedienungshilfen. Nur bis einschließlich v0.2.3.0 ist wegen des neuen Sparkle-Schlüssels ein manueller Download nötig.

Falls beim ersten Update von beta.3 **Update Error** erscheint, wähle erneut **Check for Updates** oder lade die DMG-Datei von Releases herunter. Zeigt das Dock noch das alte Symbol, beende Vowrite, entferne das Symbol aus dem Dock und öffne die App erneut im Ordner Programme.

</details>

<details>
<summary><strong>Mac · Tastenkürzel und Bearbeitung</strong></summary>

Erlaube Mikrofonzugriff und Bedienungshilfen. Klicke ins Textfeld. Starte und beende Diktate mit `⌃ ⇧ Leertaste`. Wähle unter **Languages → Translation** die Zielsprache. Starte die Übersetzung mit `⌃ ⌥ ⇧ Leertaste`. Drücke zum Beenden dieselbe Tastenkombination erneut. Bei **Hold to talk** genügt Loslassen. Esc bricht ab.

[Tastenkürzel, Szenarien, Verlauf und Wiederholung](docs/voice-guide.md#de)

</details>

<details>
<summary><strong>iPhone · Kompilieren und voller Zugriff</strong></summary>

iOS 17+. [Kompiliere App und Tastatur in Xcode aus dem Quellcode](DEV_GUIDE.md#build-the-iphone-app-and-keyboard). Erlaube Mikrofonzugriff. Füge Vowrite unter Einstellungen → Allgemein → Tastatur → Tastaturen hinzu. Aktiviere zum Aufnehmen [Vollen Zugriff erlauben](SECURITY.md#iphone-键盘).

Tippe aufs Mikrofon, dann auf **Finish**. Wähle zum Übersetzen unter **To English** die Zielsprache. Halte das Mikrofon beim Sprechen gedrückt, wische nach oben und lass los, um die Übersetzung einzufügen. Lass ohne Wischen los, um abzubrechen.

</details>

<details>
<summary><strong>Anbieter, Datenschutz und Kosten</strong></summary>

Die Spracherkennung (8 Anbieter, 14 Voreinstellungen) bestimmt die Eingabesprachen. Textmodelle (16 Anbieter, 31 Voreinstellungen) überarbeiten oder übersetzen das Transkript. Einige Anbieter übernehmen beides.

Cloud-Dienste erhalten Audio oder Text und können Gebühren berechnen. [Modelle](https://vowrite.com/de-index#models) · [Datenfluss](SECURITY.md)

</details>

[Kompilieren](DEV_GUIDE.md) · [Mitwirken](CONTRIBUTING.md) · [Mac-Änderungen](CHANGELOG.md) · [iPhone-Änderungen](CHANGELOG-IOS.md) · [MIT](LICENSE)
