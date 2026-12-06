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
| Screenshot + Editor (Pfeil, Rechteck, Stift, Text, Zuschneiden) | ✅ |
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

### Screenshot

1. Tab „Screenshot“ öffnen und **Bereich**, **Fenster** oder **Bildschirm** wählen.
   Der Notch klappt zu, dann wie gewohnt mit ⌘⇧4 auswählen (Leertaste wechselt zur
   Fensterauswahl, Esc bricht ab).
2. Danach öffnet sich der Editor:
   - Werkzeuge: Pfeil, Rechteck, Stift, Text (klicken, tippen, Enter), Zuschneiden
     (Bereich ziehen, der übrig bleiben soll)
   - Farbe und Stärke S/M/L (gilt auch für die Textgröße)
   - ⌘Z widerruft, auch das Zuschneiden
   - **Kopieren** (⌘C) legt das Ergebnis als PNG in die Zwischenablage,
     **Sichern …** (⌘S) speichert es als PNG.
3. Unter „Zuletzt“ stehen die letzten 12 Original-Aufnahmen. Klick öffnet sie erneut
   im Editor, Rechtsklick bietet Kopieren, Im Finder zeigen und Löschen.

### Versteckte Testoptionen

```bash
open build/Notchy.app --args --pin-open                    # Notch angeheftet offen starten
open build/Notchy.app --args --open-editor ~/Bild.png      # Bild direkt im Editor öffnen
build/Notchy.app/Contents/MacOS/Notchy --editor-selftest ein.png aus.png   # Editor-Export testen
```

## Berechtigungen

| Funktion | Berechtigung | Wo |
| --- | --- | --- |
| Notch, Zwischenablage | keine | – |
| Screenshot | Bildschirm- & Systemaudioaufnahme | Beim ersten Screenshot fragt macOS nach. Sonst: Banner im Tab → „Erlauben“, bzw. Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme → Notchy einschalten. **Danach Notchy neu starten** (Button „Neu starten“ im Tab). |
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
- Screenshots (Originale, die letzten 12): `~/Library/Application Support/Notchy/Screenshots/`.
  Bearbeitete Versionen landen nur dort, wo du sie sicherst, bzw. in der Zwischenablage.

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
    Screenshot/               # Aufnahme (screencapture) + Tab
      Editor/                 # Editor-Fenster, Markierungen, Export
```

### Neuen Tab hinzufügen

1. Ordner `Sources/Notchy/Tabs/<Name>/` mit einer SwiftUI-View anlegen.
2. In `Sources/Notchy/Tabs/TabRegistry.swift` einen Eintrag ergänzen:

```swift
NotchTab(id: "beispiel", title: "Beispiel", systemImage: "star") {
    AnyView(BeispielTabView())
},
```

Die Kopfzeile zeigt das Symbol automatisch an. Die View bekommt das
`NotchViewModel` als `@EnvironmentObject`, z. B. um den Notch mit
`requestCollapse()` zuzuklappen. Der Inhaltsbereich ist etwa
550 × 250 pt groß.
