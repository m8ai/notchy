# Notchy

Ein schwarzer Bereich um die MacBook-Notch, der sich beim Überfahren mit der Maus
aufklappt und Alltags-Tools in Tabs enthält. Privates Projekt, kein App Store.

- Swift + SwiftUI, macOS 14+, keine Fremdbibliotheken
- Kein Dock-Icon, nur ein Menüleisten-Symbol (Einstellungen, Beim Login starten, Beenden)
- Auf Bildschirmen ohne Notch erscheint oben mittig eine schwarze Pille

## Stand

| Tab | Status |
| --- | --- |
| Notch-Fenster (Auf-/Zuklappen, Pille ohne Notch, Anheften) | ✅ |
| Zwischenablage (50 Einträge, Text + Bilder, Suche, bleibt erhalten) | ✅ |
| Screenshot + Editor | geplant |
| Dateikonvertierung | geplant |
| Erinnerungen | geplant |
| Musik (Apple Music, Spotify, Tidal) | geplant |

## Bauen

Voraussetzung: **Xcode** muss installiert sein (die Xcode-GUI wird nicht benutzt).
Die Command Line Tools allein reichen nicht, weil ihnen das Plugin für die
SwiftUI-Makros (`@State` usw.) fehlt. Zeigt `xcode-select` auf die Command Line
Tools, nimmt das Build-Skript automatisch `/Applications/Xcode.app`.

```bash
scripts/build.sh
```

Das erzeugt `build/Notchy.app`. Weitere Optionen:

```bash
scripts/build.sh --run              # bauen und (neu) starten
scripts/build.sh --install --run    # nach /Applications kopieren und starten
scripts/build.sh --debug            # Debug-Build
```

Nur kompilieren (ohne .app):

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build
```

## Starten

```bash
open build/Notchy.app
```

Oder nach `--install` normal über Spotlight/Launchpad. Für „Beim Login starten“
sollte die App in `/Applications` liegen (`scripts/build.sh --install`).

Bedienung:

- Maus auf die Notch bzw. die Pille bewegen, um aufzuklappen
- Maus aus dem Bereich bewegen, um zuzuklappen
- 📌 in der Kopfzeile: bleibt offen, bis du es wieder löst
- ⚙︎ oder Menüleisten-Symbol → Einstellungen (Login-Start, Verzögerung beim Aufklappen, Verlauf löschen)

Zum Testen ohne Maus-Hover gibt es eine versteckte Option, die den Notch angeheftet
offen startet:

```bash
open build/Notchy.app --args --pin-open
```

## Berechtigungen

| Funktion | Berechtigung | Wo |
| --- | --- | --- |
| Notch, Zwischenablage | keine | – |
| Screenshot (geplant) | Bildschirm- & Systemaudioaufnahme | Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme |
| Erinnerungen (geplant) | Erinnerungen (Vollzugriff) | Wird beim ersten Öffnen des Tabs abgefragt; sonst Datenschutz & Sicherheit → Erinnerungen |
| Musik (geplant) | Automation für Music / Spotify / Tidal | Wird beim ersten Steuern abgefragt; sonst Datenschutz & Sicherheit → Automation → Notchy |

Die Maus-Erkennung nutzt globale Maus-Monitore und braucht **keine**
Bedienungshilfen-Berechtigung.

### Berechtigungen dauerhaft behalten (empfohlen)

Standardmäßig wird ad-hoc signiert. macOS erkennt dann jeden Neu-Build als neue App,
und erteilte Berechtigungen gehen verloren. Abhilfe ist ein eigenes, selbst
signiertes Zertifikat (einmalig):

1. **Schlüsselbundverwaltung** öffnen → Menü *Schlüsselbundverwaltung →
   Zertifikatsassistent → Zertifikat erstellen …*
2. Name: `Notchy Dev`, Identitätstyp: *Selbstsignierte Root*,
   Zertifikatstyp: *Codesignatur* → *Erstellen*
3. Prüfen: `security find-identity -p codesigning` sollte `"Notchy Dev"` zeigen.

Ab dann signiert `scripts/build.sh` automatisch mit diesem Zertifikat. Ein anderes
Zertifikat geht über `NOTCHY_SIGN_IDENTITY="Name" scripts/build.sh`.

Falls eine Berechtigung trotzdem hängt, hilft Zurücksetzen und neu erteilen, zum Beispiel:

```bash
tccutil reset ScreenCapture com.m8ai.notchy
```

## Daten

- Zwischenablage-Verlauf: `~/Library/Application Support/Notchy/Clipboard/`
  (`history.json` + Bilder als PNG)
- Einträge von Passwort-Managern (als „concealed“ oder „transient“ markiert, siehe
  nspasteboard.org) werden nicht gespeichert.
- Im Finder kopierte Dateien werden aktuell nicht erfasst.

## Projektstruktur

```
Package.swift
Support/Info.plist            # Bundle-Infos (LSUIElement, Usage-Texte)
scripts/build.sh              # baut build/Notchy.app
Sources/Notchy/
  App/                        # Einstieg, Menüleiste, Einstellungen, Login-Item
  Notch/                      # Panel, Geometrie, Form, Maus-Erkennung
  Tabs/
    TabRegistry.swift         # Liste aller Tabs
    Clipboard/                # Zwischenablage-Tab
```

### Neuen Tab hinzufügen

1. Ordner `Sources/Notchy/Tabs/<Name>/` mit einer SwiftUI-View anlegen.
2. In `Sources/Notchy/Tabs/TabRegistry.swift` einen Eintrag ergänzen:

```swift
NotchTab(id: "beispiel", title: "Beispiel", systemImage: "star") {
    AnyView(BeispielTabView())
},
```

Die Kopfzeile zeigt das Symbol automatisch an. Der Inhaltsbereich ist etwa
550 × 250 pt groß.
