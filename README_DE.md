<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/reverse.svg">
    <img src="docs/brand/wordmark.svg" alt="Vowrite" width="260">
  </picture>
</h1>

[English](README.md) · [中文](README_CN.md) · [Deutsch](README_DE.md)

Vowrite ist eine Menüleisten-App für alle, die am Mac lieber sprechen als tippen. Diktiere eine Antwort, entwirf eine E-Mail oder übersetze einen Satz. Der Text erscheint an der Cursorposition. Vowrite ist kostenlos und quelloffen. Für den Mac gibt es einen Download. Die iPhone-App und die Tastatur musst du derzeit selbst kompilieren.

[![Vowrite menu bar demo](docs/media/H-01/H-01.readme.webp)](https://vowrite.com)

## Installation ab macOS 14

Beide Downloads setzen einen Mac mit Apple-Chip (Apple Silicon) voraus.

Lade unter [Releases](https://github.com/Joevonlong/Vowrite/releases) die DMG-Datei der stabilen Version **v0.2.3.0** herunter. Öffne sie und ziehe Vowrite in den Ordner Programme. Für **v0.3.0.0-beta.3** wählst du den Eintrag mit der Kennzeichnung **Pre-release**.

Vowrite ist mit einem selbstsignierten Zertifikat signiert und wird nicht von Apple notarisiert. Unter macOS 14 beim ersten Mal per Rechtsklick **Öffnen** wählen. Ab macOS 15 umgeht Rechtsklick → Öffnen Gatekeeper nicht mehr: Öffne die App einmal, gehe dann zu **Systemeinstellungen → Datenschutz & Sicherheit** und klicke auf **Dennoch öffnen**. Danach startet sie normal.

**Hinweis zum Upgrade:** Die Beta ist mit einer neuen Code-Signing-Identität und einem neuen Sparkle-Update-Schlüssel signiert. Vowrite 0.2.3.0 und älter können sich nicht automatisch darauf aktualisieren — lade sie einmalig manuell von der Releases-Seite herunter. Danach fragt macOS erneut nach der Mikrofon- und Bedienungshilfen-Berechtigung. Spätere Updates werden automatisch installiert.

## Dein erstes Diktat

Wähle in den Einstellungen einen Spracherkennungsdienst und gib bei Bedarf deinen Schlüssel ein. Wähle für die Textbearbeitung oder Übersetzung ein Textmodell. Erlaube den Zugriff auf Mikrofon und Bedienungshilfen. Klicke in ein Textfeld, drücke das Diktatkürzel, sprich und drücke es erneut.

| Mac | Diktieren | Übersetzen |
|---|---|---|
| v0.2.3.0 | `⌥Space` | `⌥⇧Space` |
| v0.3.0.0-beta.3 | `⌃⇧Space` | `⌃⌥⇧Space` |

In beiden Downloads beendest du im Umschaltmodus auch eine Übersetzung mit dem **Diktatkürzel**. Unter **Settings → General → Keyboard Shortcuts** kannst du beide Kürzel ändern. Die Beta übernimmt eigene Kürzel und bietet zusätzliche Voice-Bar-Effekte.

## Funktionen

- Diktiere direkt oder lass deinen Text für einen Chat, eine E-Mail oder eine Notiz überarbeiten. Du kannst Gesprochenes auch in die gewählte Sprache übersetzen lassen.
- Ergänze das Wörterbuch um Eigennamen und korrigiere wiederkehrende Fehler mit Ersetzungsregeln. Im Verlauf findest du frühere Diktate.
- Wähle die Dienste für Sprache und Text unabhängig voneinander. Cloud-Dienste erhalten die jeweiligen Aufnahmen oder Texte und können Gebühren berechnen. Siehe [Datenschutz und Sicherheit](SECURITY.md) (auf Chinesisch).

Für die Spracherkennung stehen unter anderem OpenAI, Groq und Deepgram zur Wahl, für die Textbearbeitung OpenAI, DeepSeek, Claude und Gemini. Mehr dazu im [Anbieterleitfaden](docs/PROVIDER_GUIDE.md).

## Nächste Version · bislang nur im Mac-Quellcode

Wähle pro Schreibszenario **As is**, **Light**, **Smooth** oder **Rewrite**. Bestehende Anweisungen bleiben erhalten, bis du eine Stufe wählst. Die Startseite zeigt tägliche Aktivität, Gesamtwerte, häufige Wörter und die letzten Diktate. Das Wörterbuch bündelt Wortschatz und Ersetzungen.

Drücke das Übersetzungskürzel erneut zum Beenden. Bei Hold to Talk genügt für beide Kürzel das Loslassen. Du findest sie unter **Settings → Recording → Keyboard Shortcuts**. Esc bricht die Verarbeitung ab. Bei einem Übersetzungsfehler kannst du es erneut versuchen oder den Originaltext einfügen.

## iPhone · selbst kompilieren

App und Tastatur sind noch nicht im App Store. [Kompiliere beide Ziele in Xcode](DEV_GUIDE.md). Tippe zum Diktieren auf das Mikrofon und zum Beenden auf **Finish**. Zum Übersetzen hältst du das Mikrofon beim Sprechen gedrückt, wischst nach oben und lässt los. Lässt du direkt los, brichst du ab. Der Stift startet die Aufnahme im aktuellen Szenario. Tippe auf dessen Namen, um es zu wechseln. Das Diagnoseprotokoll findest du unter **Settings → Recording diagnostics**.

[Website](https://vowrite.com) · [Mac-Änderungen](CHANGELOG.md) · [iPhone-Änderungen](CHANGELOG-IOS.md) · [Mitwirken](CONTRIBUTING.md) · [Lizenz](LICENSE)
