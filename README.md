# LinkWeiche

**Website:** <https://mupf-dev.github.io/linkweiche-site/> · **Download:** [LinkWeiche.zip](https://github.com/mupf-dev/linkweiche/releases/latest/download/LinkWeiche.zip) (macOS 13+, Apple Silicon und Intel)

Browser-Auswahl für macOS, ähnlich wie BrowserTamer unter Windows. LinkWeiche wird als Standardbrowser
eingetragen und fragt bei jedem Link nach, in welchem Browser er geöffnet werden soll. Mit Regeln öffnen
bestimmte Domains automatisch im passenden Browser.

## Funktionen

- **Auswahl am Mauszeiger** mit allen installierten Browsern. `1`–`9` wählt einen Browser, `↩` den ersten, `esc` bricht ab.
- **Browser-Profile**: Profile von Edge, Chrome, Brave, Vivaldi und Chromium erscheinen als eigene Einträge (mit Name und Profilbild aus dem Browser) und öffnen im richtigen Profil.
- **Regeln** pro Domain, Wildcard oder Pfad (`github.com`, `*.atlassian.net`, `intranet.example.com/wiki`)
  - direkt in der Auswahl über „… immer mit diesem Browser öffnen“ anlegbar
- **Privates Fenster** mit `⌥`-Klick oder `⌥` + Ziffer (Chrome, Edge, Firefox, Brave, Vivaldi, Opera …)
- **`⇧` beim Klick halten**: Die Auswahl erscheint, auch wenn eine Regel greift.
- **Links bereinigen**: entfernt `utm_*`, `fbclid`, `gclid` und Ähnliches und löst Outlook-SafeLinks, Google- und Facebook-Weiterleitungen auf.
- Browser ein- und ausblenden, Reihenfolge per Drag & Drop
- Start bei der Anmeldung, Menüleisten-Symbol, Link aus der Zwischenablage öffnen
- Öffnet auch lokale HTML-Dateien

## Installieren

1. [LinkWeiche.zip](https://github.com/mupf-dev/linkweiche/releases/latest/download/LinkWeiche.zip) herunterladen, entpacken und `LinkWeiche.app` nach **Programme** ziehen.
2. Starten und im Menüleisten-Symbol **„Als Standardbrowser festlegen“** wählen.

Die App ist nur ad hoc signiert, nicht notarisiert. Blockiert macOS den Start: unter *Systemeinstellungen → Datenschutz & Sicherheit* „Dennoch öffnen“ wählen, oder `xattr -dr com.apple.quarantine /Applications/LinkWeiche.app`.
Ausführlich: [Installation](https://mupf-dev.github.io/linkweiche-site/installation.html).

## Bauen

Voraussetzung sind die Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh            # baut build/LinkWeiche.app (Universal: arm64 + x86_64)
./build.sh --install  # baut, installiert nach /Applications und startet die App
```

Danach im Menüleisten-Symbol oder in den Einstellungen **„Als Standardbrowser festlegen“** wählen und den
Systemdialog bestätigen.

## Lizenz

[MIT](LICENSE)
