# Notchy – Projektstatus

> Arbeitsdokument für die Weiterentwicklung. Wird bei jedem Schritt mit aktualisiert.
> Stand: 6. Dezember 2026 · letzter Commit vor dieser Datei: `a3763a4`

## 1. Was ist Notchy?

Eine private macOS-App (kein App Store, keine Verteilung) für **einen Nutzer**. Ein
schwarzer Bereich um die MacBook-Notch klappt beim Überfahren mit der Maus auf
(600 × 346 pt) und enthält Alltags-Tools in Tabs. Zugeklappt ist er genau so groß wie
die Notch und damit unsichtbar. Auf Bildschirmen ohne Notch erscheint oben mittig eine
schwarze Pille. Kein Dock-Icon, nur ein Menüleisten-Symbol (Einstellungen, Beim Login
starten, Beenden).

Tabs (Reihenfolge in der Tab-Leiste): **Zwischenablage · Screenshot · Quick Tools ·
Kalender · Erinnerungen · Musik · Timer · Later** (Standard; der Nutzer kann sie in den
Einstellungen ändern)

## 2. Absprachen mit dem Nutzer

- **Sprache:** Deutsch, in UI, README, Kommentaren, Commits und im Chat.
- **Vorgehen:** Schritt für Schritt. **Pro Schritt ein Commit**, danach testet der
  Nutzer auf seinem Mac und meldet Fehler.
- **Pushen nur nach Rückfrage.** Nach jedem Commit fragen: „Erst testen oder gleich
  pushen?“
- **Keine Fremdbibliotheken**, wenn es ohne geht. Aktuell kommt alles aus macOS selbst.
  Externe Programme wie ffmpeg wurden wieder entfernt.
- **Nicht nötig:** App-Store-Tauglichkeit, Notarisierung, Lokalisierung.
- **Keine echten Nutzerdaten anfassen,** wenn es sich vermeiden lässt: keine Test-Erinnerungen
  anlegen, keine Musik abspielen, keine AirDrop-Übertragung starten. Für Tests gibt es
  versteckte Startoptionen (siehe 4).
- Im Repo stand anfangs eine parallel entstandene Fassung (`0b1446f`). Der Nutzer hat
  entschieden, diese Fassung zu verwerfen. Sie ist gelöscht und nicht mehr relevant.

## 3. Umgebung

| Was | Wert |
| --- | --- |
| Repo | `github.com/m8ai/notchy`, Branch `main` (einziger Branch) |
| Lokaler Ordner | `~/Documents/Claude/Notchy` |
| Git-Autor (nur in diesem Repo) | `Alexander Mate <m8ai@users.noreply.github.com>` (bewusst die noreply-Adresse) |
| Push | über `gh` (Homebrew, angemeldet als `m8ai`), `PATH` muss `/opt/homebrew/bin` enthalten |
| Ziel- und Entwicklungs-Mac | MacBook Air M4 (Mac16,12), macOS 27.2, Bildschirm 1710 × 1112 pt, Notch 208 × 37,5 pt, **kein externer Monitor** (einziges Zielgerät, Stand 6.12.2026) |
| Swift | 6.4, Package im Swift-5-Sprachmodus (`swift-tools-version:5.10`), Ziel macOS 14+ |
| Xcode | `/Applications/Xcode.app` (27.2), wird nur als Toolchain genutzt, nicht als GUI |
| Signatur | selbst signiertes Zertifikat **„Notchy Dev“** im Schlüsselbund, damit Berechtigungen Neu-Builds überleben |
| Bundle-ID | `com.m8ai.notchy` |

**Wichtig:** `xcode-select` zeigt auf die Command Line Tools. Denen fehlt das
SwiftUI-Makro-Plugin (`@State` scheitert). Deshalb immer mit
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` bauen. `scripts/build.sh`
macht das automatisch.

## 4. Bauen, starten, testen

```bash
scripts/build.sh                 # baut build/Notchy.app (Release, signiert)
scripts/build.sh --run           # bauen und neu starten
scripts/build.sh --install --run # nach /Applications kopieren (für „Beim Login starten“)
scripts/make-dmg.sh              # Universal-Build (arm64 + x86_64) → build/Notchy-<Version>.dmg
scripts/make-video.sh [--dry]    # Vorstellungsvideo → build/Notchy-Vorstellung.mp4 (steuert die Maus!)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build   # nur kompilieren
```

Es gibt keine Unit-Tests (XCTest fehlt ohne Xcode-Projekt). Stattdessen gibt es
**versteckte Startoptionen** in `Sources/Notchy/App/DebugHooks.swift`:

| Option | Zweck |
| --- | --- |
| `--pin-open` | Notch angeheftet offen starten (für Screenshots der Oberfläche) |
| `--open-settings` | Einstellungsfenster öffnen (Fenster-ID per `CGWindowListCopyWindowInfo`, dann `screencapture -l <id>`) |
| `-tabOrder <ids>` | Tab-Reihenfolge nur für diesen Start, z. B. `later,timer,clipboard` |
| `-disabledTabs <ids>` | Tabs nur für diesen Start ausschalten, z. B. `music,timer` |
| `-selectedTab <id>` | Tab vorwählen: `clipboard`, `screenshot`, `filetools` (= Quick Tools), `calendar`, `reminders`, `music`, `timer`, `later`, `cable`, `scroll`, `ambient`, `radio` |
| `--open-editor <bild>` | Bild direkt im Screenshot-Editor öffnen |
| `--editor-selftest <ein> <aus>` | alle Markierungen + 3 Exporte (schlicht, verschönert, JPEG), dann beenden |
| `--stage <dateien …>` | Dateien im Quick-Tools-Tab ablegen |
| `--stage-text <text>` | Text/Link im Quick-Tools-Tab ablegen |
| `--filetool <aktion> <dateien …>` | Quick-Tools-Dateiaktion ausführen, Ergebnis ausgeben, beenden |
| `--calendar-demo` | Kalender mit Beispielterminen (einer in 8 Min → Ankündigung), liest den echten Kalender nicht |
| `--timer <dauer>` | Timer starten (`8s`, `7:30`, `5`) |
| `--anim-selftest [--focused]` | Notch 6-mal auf- und zuklappen, Bildabstände messen, ausgeben, beenden (`--focused`: Fenster hat den Tastaturfokus) |
| `--timer-selftest` | Sekundentakt, Pause, Weiter, +1 Min und Ablauf prüfen (ca. 6 s, ein Ton). Ändert die Timer-Einstellungen, vorher sichern |
| `--timer-cancel` | laufenden Timer samt geplanter Mitteilung abbrechen (Aufräumen nach Tests) |
| `--clipboard-selftest` | Text und Bilder über eine eigene Zwischenablage und einen temporären Ordner erfassen; der echte Verlauf bleibt unberührt |
| `--parse-durations <a> <b> …` | Zeit-Eingaben auswerten, ausgeben, beenden |
| `--later-demo` | Later mit Beispieldaten, speichert nichts (echte Einträge bleiben unberührt) |
| `--later-parse <a> <b> …` | Later-Schnelleingaben auswerten (Text, Tags, Link), ausgeben, beenden |
| `--later-add <eingabe>` | im Demo-Speicher merken, Seitentitel laden, ausgeben, beenden |
| `--cable-demo` | Kabel-Tab mit Beispielanschlüssen (Thunderbolt-Dock, 96-W-Netzteil mit 60-W-Kabel, MagSafe frei) |
| `--scroll-selftest` | Umkehr an künstlichen Scroll-Ereignissen (Zeilen/Pixel, mit/ohne waagerecht), Status (System natürlich, Bedienungshilfen) |
| `--scroll-tap-selftest` | echter Tap: Lausch-Tap dahinter, je +1/−1 Zeile mit und ohne Umkehr (netto kein Scrollen), löscht seine Einstellungen wieder |
| `--perf-selftest` | Laufzeit häufiger Abfragen (Kabel lesen, Scroll-`update()`, Berechtigung, Systemeinstellung, Umkehr je Ereignis, Bild aufbereiten, Cover verkleinern) plus Prüfung von Musik-Status und Sammel-Laden, ausgeben, beenden |
| `--ambient-selftest` | alle 16 Hintergrundgeräusche wie der Player laden (mit Überblendung), Länge und Sprung am Schleifenübergang ausgeben, beenden. Mit `-ambientVolume 0` zusätzlich lautlos Abspielen/Stoppen prüfen |
| `--ambient <id>` | Hintergrundgeräusch starten, z. B. `Rain`; **mit `-ambientVolume 0` lautlos** (sonst hörbar!) |
| `--radio-demo` | Radio-Tab mit Beispielsendern, speichert nichts; mit `-radioQuery "fun radio"` gleich suchen, `--radio-play` ersten Sender **stumm** abspielen, `--radio-airplay` AirPlay-Auswahl öffnen (wählt nichts aus) und prüfen, ob der Notch offen bleibt |
| `--radio-selftest` | mit `-ambientVolume 0` starten: Sendersuche, Wiedergabe (https und http), fester Lautsprecher, Trennen, Standardgerät-Wechsel, Wechselspiel mit den Geräuschen, toter Sender. Stumm, braucht Internet, ca. 15 s, speichert nichts |
| `--cable-dump` | Anschlüsse aus der IORegistry lesen (VDOs, Netzteil-Stufen, Hinweise), ausgeben, beenden; mit `--cable-demo` die Beispiele |

Bewährter Ablauf, um die Oberfläche zu prüfen:
`open build/Notchy.app --args --pin-open -selectedTab timer` → `screencapture -x` → Bild
zuschneiden und ansehen. Selbsttests mit `--editor-selftest` / `--filetool` laufen
direkt über `build/Notchy.app/Contents/MacOS/Notchy …`.

**Nach Tests aufräumen:** einen laufenden Test-Timer löschen
(`defaults delete com.m8ai.notchy timerEnd`), Test-Einstellungen zurücksetzen, danach
Notchy wieder normal starten (`open build/Notchy.app`).

## 5. Architektur

```
Package.swift                       # ein executableTarget „Notchy“
Support/Info.plist                  # Version 1.4, Copyright, LSUIElement, Icon, Usage-Texte (Erinnerungen, Kalender, Apple Events)
Support/AppIcon.icns                # App-Icon (großes schwarzes „N“ auf Violett-Blau-Verlauf); neu zeichnen mit scripts/make-icon.sh (make-icon.swift)
scripts/build.sh                    # Build → .app-Bundle → Signatur → optional install/run
Sources/Notchy/
  App/        main.swift (NSApplication, .accessory), AppDelegate (Start, unsichtbares
              Hauptmenü für ⌘C/⌘V/⌘Z), StatusItemController (Menüleiste),
              SettingsWindow, LoginItem (SMAppService), Settings (UserDefaults-Keys),
              DebugHooks, ReloadThrottle (fasst viele Änderungsmeldungen zusammen)
  Notch/      NotchPanel (randloses NSPanel über der Menüleiste, nonactivating),
              NotchController (Position, Maus-Erkennung, Auf-/Zuklappen, Datei-Drag),
              NotchViewModel (Zustand, Größen, Hover-Bereiche, Live-Anzeige),
              NotchGeometry (Notch-Maße bzw. Pille), NotchShape, NotchRootView
  Tabs/       TabRegistry.swift (Liste aller Tabs) + je Tab ein Ordner
```

**Notch-Mechanik**

- Das Panel hat eine feste Größe (aufgeklappt + Schatten). Zugeklappt hat es
  `ignoresMouseEvents = true`, damit die Menüleiste darunter bedienbar bleibt.
- Die Maus wird über globale und lokale Event-Monitore verfolgt (`mouseMoved`, `dragged`).
  Das braucht **keine** Bedienungshilfen-Berechtigung. Aufgeklappt prüft zusätzlich ein
  Timer (0,1 s), ob die Maus den Bereich verlässt. Danach wird nach 0,25 s zugeklappt.
  Aufklapp-Verzögerung einstellbar (Standard 0,1 s).
- Beim Ziehen auf den Notch prüft ein Timer (0,15 s) das Drag-Pasteboard. Er läuft nur,
  solange die linke Maustaste gedrückt ist (Start bei `leftMouseDown`/`leftMouseDragged`,
  stoppt sich beim Loslassen selbst). Bei Dateien
  öffnet sich der Notch mit dem ersten Tab, der `acceptsFileDrops` hat, bei Links oder
  Text mit dem ersten, der `acceptsLinkDrops` hat. Beides ist Quick Tools.
- `NotchViewModel`:
  - `requestCollapse()` / `requestExpand(tabID:)`: Tabs können den Notch zu- oder aufklappen.
  - `isHoverSuppressed`: kein Aufklappen per Hover, z. B. während der Screenshot-Auswahl.
  - `isPinned`: Notch bleibt offen.
  - `isHeldOpen`: vorübergehend offen halten, solange die AirPlay-Auswahl offen ist.
- **Live-Anzeige** (`NotchViewModel.activity`): zugeklappt wird der Notch um 2 × 72 pt
  breiter und zeigt links ein Symbol, rechts einen kurzen Text. Quellen setzen sie mit
  `setActivity(_:source:priority:)`, die höchste Priorität gewinnt: Timer 10, Kalender 5,
  Ambient und Radio 3.
- Tabs bekommen das `NotchViewModel` als `@EnvironmentObject`.
- **Tab-Reihenfolge:** `TabRegistry.ordered(_:)` sortiert nach `tabOrder` (kommagetrennte
  IDs aus den Einstellungen); neue Tabs kommen automatisch hinten dazu.
- **Tabs ein/aus:** `disabledTabs` (kommagetrennte IDs). `TabRegistry.visible` liefert die
  eingeschalteten in Nutzer-Reihenfolge (sind alle aus, gelten alle als an), `isEnabled(_:)`
  prüft einzeln. Ausgeschaltet heißt auch: Zwischenablage zeichnet nicht auf, Kalender
  kündigt nicht an, Ziehen öffnet den Notch nur, wenn ein eingeschalteter Tab es annimmt.
  Ist der gewählte Tab aus, zeigt der Notch den ersten eingeschalteten. Ziehen in den
  Einstellungen läuft über `.draggable`/`.dropDestination` (Text „notchy-tab:<id>“), weil
  `.onMove` in einer gruppierten `Form` unter macOS nicht greift.
- **Menüleisten-Symbol:** in `StatusItemController.menuBarImage()` gezeichnet: abgerundetes
  Quadrat mit ausgespartem „N“ (SF Pro Rounded Black), Vorlagenbild.
- **Einstellungen:** Fenster mit fester Höhe (max. 860 pt), Formular scrollt. Oben Info-Bereich (Icon, „Notchy“, „Everything you need, right at the
  notch.“, Version + Build, eine Zeile Abstand, „© Alexander Mate“), dann Allgemein, Tabs (ein/aus + Reihenfolge), Kalender (Ankündigung, Kalender je Konto ein/aus), Zwischenablage.
- **Kopfbereich zweizeilig** (`ExpandedNotchView`): Zeile 1 neben der Kamera zeigt links
  Symbol + Titel des aktiven Tabs (14 pt fett), rechts Anheften und Einstellungen.
  Zeile 2 unter der Kamera ist die Tab-Leiste (`TabBarButton`), **linksbündig**; der aktive
  Tab ist eine Kapsel mit Symbol und Namen, die beim Wechseln mitgleitet
  (`matchedGeometryEffect`). Symbole sitzen aktiv wie inaktiv an derselben Stelle, der
  Name schiebt nur die Tabs rechts davon weiter (Wunsch des Nutzers).

**Neuen Tab hinzufügen:** Ordner `Sources/Notchy/Tabs/<Name>/` mit SwiftUI-View, dann
einen Eintrag in `TabRegistry.all`. Inhaltsfläche ca. 550 × 250 pt, dunkles Design
(weiße Schrift, `Color.white.opacity(…)`-Flächen).

**Datenablage**

| Was | Wo |
| --- | --- |
| Zwischenablage-Verlauf | `~/Library/Application Support/Notchy/Clipboard/` (`history.json` + `Images/*.png`) |
| Ausgeblendete Kalender, Ankündigung an/aus | UserDefaults `calendarHidden`, `calendarLiveActivity` |
| Later-Einträge | `~/Library/Application Support/Notchy/Later/items.json` |
| Screenshot-Originale (letzte 12) | `~/Library/Application Support/Notchy/Screenshots/` |
| Editor-Exporte zum Ziehen/Teilen | `$TMPDIR/Notchy-Export/` |
| Radio | UserDefaults `radioStations` (JSON), `radioCurrent` (JSON), `radioVolume`, `radioOutput`, `radioOutputName` |
| Einstellungen | UserDefaults `com.m8ai.notchy`: `hoverDelay`, `selectedTab`, `tabOrder`, `disabledTabs`, `remindersSelectedList`, `fileToolsConvertFormat`, `fileToolsResizePreset`, `fileToolsCompressLevel`, `timerDuration`, `timerLabel`, `timerEnd`, `timerPausedRemaining`, `timerTotal`, `screenshotBeautify` (JSON), `screenshotLastSaveDirectory`, `scrollReverseEnabled`, `scrollTrackpadDirection`, `scrollMouseDirection`, `scrollReverseHorizontal`, `ambientSound`, `ambientVolume`, `ambientStopAfter` |

## 6. Funktionen und Teststand

Legende: ✅ vom Nutzer bestätigt · 🧪 von Claude getestet (Selbsttest/Screenshot), vom
Nutzer noch nicht bestätigt · ⚠️ ungetestet

| Bereich | Inhalt | Technik | Stand |
| --- | --- | --- | --- |
| Notch-Fenster | Hover auf/zu, Pille ohne Notch, Anheften, Einstellungen (Tabs ein/aus + Reihenfolge), Login-Start | NSPanel, Event-Monitore, SMAppService | ✅ (Pille ohne Notch ⚠️, Login-Start ⚠️, Tab-Reihenfolge: Pfeile ✅, Ziehen 🧪 per simuliertem Mauszug; Tabs ein/aus 🧪 per simuliertem Klick; Datei auf den Notch ziehen nach dem Leistungs-Umbau 🧪 per simuliertem Drag-Pasteboard) |
| Zwischenablage | 50 Einträge Text + Bilder, Suche, Klick kopiert, bleibt erhalten, Passwort-Manager ignoriert | Polling `changeCount` 0,5 s | ✅ |
| Screenshot | Bereich/Fenster/Bildschirm, letzte 12 Aufnahmen | `/usr/sbin/screencapture` | ✅ |
| Screenshot-Editor v2 | Auswählen/Verschieben, Pfeil, Linie, Rechteck, Ellipse, Stift, Textmarker, Text, Nummern, Weichzeichnen, Verpixeln, Zuschneiden, 9 Farben, S/M/L, Undo/Redo; Verschönern (Format, Hintergrund, Abstand, Ecken, Schatten, Neigung, Fensterrahmen); Export PNG/JPEG 1x/2x, Teilen, Bild ziehen | SwiftUI Canvas + ImageRenderer, CoreImage | 🧪 Export & Darstellung · ⚠️ Mausbedienung, Teilen, Bild ziehen |
| Quick Tools (früher File Tools; intern weiter `FileTools*`, ID `filetools`) | Dateien: Konvertieren (PNG/JPG/HEIC), Resize, Komprimieren (Bilder + PDF), Text kopieren (OCR), PDF erstellen, AirDrop, ZIP; Text/Links: In Later speichern, Kopieren, Im Browser öffnen, AirDrop | ImageIO, Vision, PDFKit, `ditto`, NSSharingService | Dateien ✅ · Text/Links 🧪 Ansicht · ⚠️ Ziehen von Text, Text-Aktionen |
| Kalender | Monatsübersicht mit KW (ISO) und Termin-Punkten, Tag wählen; nächste 7 Tage, ganztägig/laufend/bald, Beitreten-Knopf (Zoom, Teams, Meet, Webex, FaceTime …), Termin öffnen, Ankündigung im zugeklappten Notch 15 Min vorher; Kalender-Auswahl und Ankündigung an/aus in den Einstellungen | EventKit (nur lesen) | 🧪 Ansicht + Ankündigung mit Beispielterminen · ⚠️ echter Kalender, Berechtigung, Klicks |
| Erinnerungen | Listen, offene Einträge, abhaken, neu (mit Datum), löschen | EventKit | ✅ |
| Musik | Titel, Cover, Fortschritt, Zurück/Play/Weiter; Apple Music, Spotify, Tidal | AppleScript + verteilte Benachrichtigungen; Tidal: Fenstertitel + Medientasten | ⚠️ (nur Ansicht ohne Player 🧪) |
| Timer | Schnellwahl, freie Eingabe, Pause, +1 Min, Alarm (Ton, Mitteilung, Notch klappt auf), Restzeit im zugeklappten Notch, übersteht Neustart | `Date`-basiert, UNUserNotificationCenter | 🧪 Ablauf & Live-Anzeige · ⚠️ Knöpfe, Mitteilung |
| Kabel | USB-C/MagSafe-Anschlüsse: Verbindungsart, Kabel-E-Marker (Datenrate, Watt, aktiv/passiv, Länge aus der Latenz, Hersteller, XID), USB-Geräte mit Name und echter Geschwindigkeit (auch hinter Hubs), Netzteil-Stufen mit ausgehandelter, PD-Gegenüber, Hinweise (Kabel bremst Laden nur bei Vertrag an der Kabelgrenze, USB-3-Gerät läuft mit USB 2.0, Überstrom); Idee nach WhatCable und CablePeek (MIT), am 14.12.2026 mit beiden abgeglichen | IORegistry: Anschlüsse über `IOPort` (Fallback `AppleHPMInterfaceType…`/`AppleTCControllerType…`), `IOPortTransportComponentCCUSBPDSOP`/`SOPp` (`Metadata`→`VDOs`), `IOPortFeaturePowerSource` auch unter `IOPortFeaturePowerIn`, USB-Geräte über `AppleUSBHostPort` (`UsbIOPort` → Anschlussname) und `IOUSBHostDevice` (`UsbLinkSpeed`, `bcdUSB`, `bDeviceClass`), `AppleSmartBattery`; Abfrage 1,5 s nur bei offenem Tab | 🧪 Auslesen ohne Kabel (Anschlussnamen passen zu `UsbIOPort`), Ansicht + Hinweise mit Beispieldaten · ⚠️ echte Kabel/Netzteile/USB-Geräte |
| Scrollen | Scrollrichtung für Trackpad (stufenlos, auch Magic Mouse) und Mausrad (Raster) getrennt, waagerecht wahlweise mit; Idee nach Scroll Reverser (Apache 2.0) | Aktiver `CGEventTap` (Session, hinten angehängt) auf eigenem Thread; dreht `DeltaAxis`, `PointDeltaAxis`, `FixedPtDeltaAxis`; läuft nur, wenn eingeschaltet, berechtigt, Tab an und etwas umzukehren ist; Systemeinstellung über `com.apple.swipescrolldirection` | 🧪 Umkehr-Logik, Tap Ende zu Ende (Lausch-Tap), Ansicht · ⚠️ echtes Trackpad/Mausrad, Magic Mouse |
| Ambient (bis 1.2 „Hintergrundgeräusche“ bzw. „Geräusche“) | 16 Klänge von macOS mit deutschen Systemnamen, Kachel-Auswahl, Abspielen/Anhalten, Überblenden beim Wechsel, Lautstärke, „Stoppen nach“ 15 Min–2 Std, Anzeige im zugeklappten Notch (Priorität 3, unter Kalender und Timer) | Dateien aus `/System/Library/PrivateFrameworks/HearingUtilities.framework/Resources/<Name>.m4a` (dieselben wie die Systemfunktion), AVAudioEngine + AVAudioPlayerNode, ganze Datei als PCM mit 0,1 s Überblendung am Schleifenende; Engine läuft nur beim Abspielen | 🧪 alle Dateien laden, Schleifenübergang, Ansicht, Live-Anzeige, CPU (0,4 % zu, 0,7 % mit offenem Tab) · ⚠️ Hören, Ausgabegerät wechseln, Timer |
| Radio | Webradio: Suche und „Beliebt“ über radio-browser.info, eigene Stream-Adressen, gemerkte Sender als Kacheln, Titelanzeige, Lautstärke, Lautsprecher am Mac fest wählbar, AirPlay-Auswahl (Sonos, HomePod), Anzeige im zugeklappten Notch (Priorität 3) | Ein `AVPlayer` für alle Sender; `audioOutputDeviceUniqueID` + Core Audio für Geräte am Mac, `AVRoutePickerView` mit `player` für AirPlay; `NSAllowsArbitraryLoadsForMedia` für http-Sender | ✅ Wiedergabe, auch über AirPlay (HomePod, Sonos; vom Nutzer bestätigt 1.1.2027) · 🧪 `--radio-selftest` (stumm) · ⚠️ Bluetooth-Kopfhörer, Trennen eines echten Lautsprechers |
| Later | Links/Notizen/Ideen merken, `#tags` in der Eingabe, Art automatisch, Seitentitel laden, Suche, Tag- und Art-Filter, Bearbeiten, Löschen mit Rückgängig, Links/Text auf den Notch ziehen | JSON-Datei, NSDataDetector, LinkPresentation | 🧪 Eingabe-Auswertung, Titel laden, Ansicht · ⚠️ Mausbedienung, Bearbeiten, Ziehen |

## 7. Berechtigungen

| Funktion | Berechtigung | Status beim Nutzer |
| --- | --- | --- |
| Screenshot, Tidal-Titel | Bildschirm- & Systemaudioaufnahme | erteilt |
| Erinnerungen | Erinnerungen (Vollzugriff) | erteilt |
| Kalender | Kalender (Vollzugriff) | noch nicht gefragt |
| Musik (Music, Spotify) | Automation | unbekannt |
| Musik (Tidal-Steuerung), Scrollen | Bedienungshilfen | erteilt (laut `AXIsProcessTrusted`, 13.12.2026) |
| Timer | Mitteilungen | unbekannt |

## 8. Bekannte Einschränkungen und offene Punkte

- **Tab-Leiste:** Sie liegt unter der Kamera und ist 548 pt breit. Mit
  12 Tabs (je 34 pt, 2 pt Abstand) ist sie **voll**: Ist „Zwischenablage“ aktiv, sind 545 pt
  belegt. Für einen 13. Tab braucht es kürzere Namen (`shortTitle`) oder schmalere Knöpfe.
- **Quick Tools:** Ziehen von Text öffnet den Notch auch, wenn man nur zufällig
  markierten Text über den Notch zieht.
- **Later:** Kein Export, keine Erinnerung an gemerkte Links.
- **Kalender:** nur lesen, kein Anlegen von Terminen. „Termin öffnen“ nutzt die
  inoffizielle Adresse `ical://ekevent/…`; klappt das nicht, öffnet sich nur die App.
- **Tidal:** Das Titelformat im Fenstertitel („Titel - Interpret“) ist eine Annahme und
  ungeprüft. Medientasten gehen an die App, die zuletzt abgespielt hat. Für Tidal gibt es
  kein Cover, kein Album und keinen Fortschritt.
- **Zwischenablage:** Im Finder kopierte Dateien werden nicht erfasst.
- **Leistung:** Im Leerlauf weckt nur noch die Zwischenablage (0,5 s) die App regelmäßig,
  dazu der Kalender alle 20 s. Musik-, Timer-, Kabel- und Scroll-Tab fragen nur ab, solange
  sie offen sind bzw. gebraucht werden. Der Scroll-Tap läuft nur bei eingeschalteter Umkehr,
  auf eigenem Thread, und wacht nur bei Scroll-Ereignissen auf. Messung 13.12.2026
  (`top`, `footprint`, `--perf-selftest`): Leerlauf 0–0,1 % CPU, ca. 1,5 Aufwachvorgänge/s,
  34 MB; aufgeklappt mit Kabel- oder Scroll-Tab 0,2 % CPU. Kabel lesen 0,1 ms (alle 1,5 s
  bei offenem Tab), Scroll-`update()` 2 µs, Umkehr je Scroll-Ereignis 0,08 µs.
  Mausbewegungen verfälschen die Zahl der Aufwachvorgänge in `top`, weil die
  globalen Maus-Monitore bei jeder Bewegung feuern.
- **Zuklappen:** eigene Animation (`NotchRootView.collapseAnimation`, ohne Nachfedern), der Inhalt
  schrumpft beim Ausblenden mit. Vorher blieb er starr stehen und wurde vom Rand abgeschnitten,
  das wirkte hakelig. Per Bildschirmaufnahme Bild für Bild geprüft (normal, mit Fokus, mit Live-Anzeige).
- **Leistung, Durchgang 22.12.2026:** Nach 4 Tagen Laufzeit 4 Min CPU-Zeit, kein nennenswertes
  Speicherleck. Geändert:
  - Timer: weckt einmal je Sekunde statt viermal, der Ring gleitet nur noch bei Timern bis
    2 Min. Offener Timer-Tab (5 Min) vorher 6,2 %, jetzt 0,9 % CPU (gleiche Bedingungen,
    Bildschirm gesperrt); eine frühere Messung der alten Version lag bei 12,5 %.
  - Zwischenablage: Bilder werden im Hintergrund umgewandelt (Bildschirmgröße ca. 200–250 ms).
  - Musik: Cover nur bei offenem Tab und verkleinert laden, kein Neuzeichnen, wenn der Titel
    nur weiterläuft, keine aufgestauten Abfragen, Titel-ID aus der Mitteilung umgerechnet
    (sonst lud das Cover doppelt). ⚠️ Nur mit künstlichen Daten geprüft, nicht mit einem Player.
  - Kalender/Erinnerungen: viele Änderungsmeldungen kurz nacheinander lösen höchstens zwei
    Ladevorgänge je 0,5 s aus.
  - Hintergrundgeräusche: Audiosystem erst beim ersten Abspielen, Klangdaten nach dem Stoppen
    freigeben.
- **Kalender:** `events(in:)` speichert Ergebnisse bis zum nächsten `reload()`. Ändert sich
  ein Kalender, ohne dass `EKEventStoreChanged` kommt, sieht man das erst nach dem
  nächsten Laden (Tab öffnen, Tageswechsel).
- **Editor:**
  - Markierungen lassen sich verschieben, aber nicht in der Größe ändern.
  - Bereits gesetzter Text kann nicht nachträglich bearbeitet werden.
  - Bei Neigung ≠ 0 treffen Mausklicks im Vorschaubild nicht exakt.
  - ⌘C kopiert im Editor immer das Bild, auch während man Text tippt.
- **Mehrere Bildschirme:** Der Notch sitzt immer auf dem Bildschirm mit Notch, sonst auf
  dem Hauptbildschirm. Eine Auswahl dafür gibt es nicht.
- **Weitergabe:** Das DMG ist mit dem eigenen Zertifikat „Notchy Dev“ signiert, aber nicht
  notarisiert (keine Developer ID). Gatekeeper blockiert den ersten Start, Empfänger
  brauchen „Dennoch öffnen“ (steht in `Installation.txt`). Die Intel-Variante ist gebaut,
  aber auf keinem Intel-Mac getestet. Die versteckten Startoptionen sind auch im DMG-Build
  enthalten (nur per Kommandozeile erreichbar).
- **Homebrew:** Der Cask liegt in `Casks/notchy.rb` in diesem Repo (Tap mit Adresse) und lädt das DMG
  aus dem GitHub-Release. Prüfsumme und Release-Datei müssen zusammenpassen: ein veröffentlichtes
  DMG nie austauschen, sondern eine neue Version anlegen (Schritte in der README).
- **Vorstellungsvideo:** Die Klickpunkte in `scripts/make-video.swift` sind fest, relativ zur
  Bildschirmmitte und für 1710 × 1112 pt gemessen. Nach Layout-Änderungen erst
  `--dry` laufen lassen und die Screenshots prüfen. Schutz: Ist der eigene Hintergrund nicht
  sichtbar (Vollbild-App, anderer Schreibtisch), bricht es ab und verwirft die Aufnahme.
  Mitteilungsbanner oben rechts könnten am rechten Rand ins Bild ragen.
- **Kabel:** Schlüssel und Datenformate der IORegistry stammen aus WhatCable, CablePeek und
  der USB-PD-Spezifikation, mit echtem Kabel noch nicht geprüft (beim Bau steckte nichts).
  Die USB-Schlüssel (`UsbLinkSpeed`, `USB Product Name`, `bcdUSB`) ebenso. USB-Geräte
  hinter einem Thunderbolt-Dock hängen an dessen eigenem USB-Controller und erscheinen
  deshalb nicht. Keine Thunderbolt-Topologie, keine Displays, keine MagSafe-Kabelkennung,
  keine Einblendung beim Einstecken. Die Herstellerliste ist kurz, sonst steht die Vendor-ID da.
- **Scrollen:** Für Bedienungshilfen gibt es keinen Usage-Text in der Info.plist (macOS
  kennt dafür keinen Schlüssel). Die Magic Mouse zählt als Trackpad, weil nur nach
  stufenlos/Raster unterschieden wird (Scroll Reverser fragt dafür das HID-Gerät über
  private API ab). Kein Umkehren nach App, keine eigene Schrittweite fürs Mausrad. Das
  IOHID-Feld im Ereignis wird nicht mitgedreht (Scroll Reverser tut das per privater API).
  Sollte eine App trotzdem falsch herum scrollen, liegt es vermutlich daran.
- **Ambient:** Die Klangdateien liegen in einem privaten Systemordner; ändert
  Apple Ort oder Namen, fehlen Kacheln (der Tab zeigt nur vorhandene). Es sind die kurzen,
  mitgelieferten Schleifen (9–22 s), nicht die längeren Versionen, die macOS bei Bedarf
  lädt. Keine Kopplung mit der Systemfunktion (Kontrollzentrum, Equalizer, „mit Medien
  abspielen“). Die Anzeige im zugeklappten Notch zeigt nur den Kurznamen. Eine dauerhaft
  wiederholte SwiftUI-Symbolanimation kostete bei offenem Tab 13 % CPU und wurde entfernt.
- **Radio:**
  - AirPlay-Lautsprecher lassen sich nicht einzeln in der Lautsprecherliste zeigen: macOS nennt
    sie nur in seinem eigenen Auswahlfenster (geprüft 1.1.2027; `AVOutputDeviceDiscoverySession`
    meldet Apps ohne Apple-Berechtigung nur, dass es welche gibt). Sonos ginge direkt über die
    lokale Sonos-Schnittstelle (dann mit Berechtigung „Lokales Netzwerk“), der HomePod nicht.
  - AirPlay: macOS verrät der App nicht, ob und welcher AirPlay-Lautsprecher gewählt ist; die
    Wahl gilt bis zum Beenden von Notchy. Notchy leitet es ab (`checkRoute`): Radio läuft, aber
    der eigene Prozess gibt keinen Ton auf einem Gerät am Mac aus (Core Audio,
    `kAudioProcessProperty…`). Dann steht der Haken bei „HomePod, Sonos …“. **Mit echtem AirPlay
    noch zu bestätigen**, ebenso der Rückweg: Ein Klick auf ein Gerät am Mac legt nach einer
    AirPlay-Auswahl einen neuen `AVPlayer` an, weil die Wahl am Player hängt.
  - Die Standardausgabe des Macs wird nicht fest gewählt (`radioOutput` leer): Das Radio folgt ihr,
    z. B. auf AirPods. Andere Geräte bleiben fest gewählt, auch nach einem Neustart.
  - Fun Radio läuft über den Icecast-Stream (`icecast.funradio.fr`), der keine Titel
    mitschickt. Der HLS-Stream mit Titeln und Cover braucht einen Schlüssel in der Adresse.
  - Kein Ogg/Opus/FLAC, keine `.pls`-Listen, keine Senderlogos (würden bei fremden Servern
    laden). Kacheln lassen sich nicht umsortieren.
- **Kein globales Tastenkürzel** (z. B. für Screenshot oder Notch öffnen).
- **„Beim Login starten“** funktioniert nur zuverlässig aus `/Applications`
  (`scripts/build.sh --install`).

## 9. Verlauf

| Commit | Schritt |
| --- | --- |
| `a471c57` | Grundgerüst, Notch-Fenster und Zwischenablage-Tab |
| `67c9a33` | Screenshot-Tab mit Editor |
| `bfffd1a` | Dateikonvertierung-Tab (Bilder, Video, Audio; später ersetzt) |
| `c7bf957` | Erinnerungen-Tab |
| `a3c759b` | Musik-Tab |
| `4cc0355` | Konvertieren-Tab wird zu „File Tools“ (Audio/Video, WebP-Ausgabe, ffmpeg entfernt) |
| `76208ec` | Timer-Tab mit Live-Anzeige im Notch |
| `a3763a4` | Screenshot-Editor ausgebaut (Werkzeuge, Verschönern, Export) |
| `7a42b3a`, `aa322db` | STATUS.md und CLAUDE.md, Zielgerät eingetragen |
| `686473e` | Later-Tab (Links, Notizen, Ideen mit Tags), Tab-Symbole passen sich der Breite an |
| `a1ad456` | Zweizeiliger Kopfbereich: Titel fett neben der Kamera, Tab-Leiste darunter; Notch 340 pt hoch |
| `7626bfc` | Version 1.0, App-Icon, Info-Bereich und Tab-Reihenfolge in den Einstellungen |
| `f5f0669` | Icon: großes schwarzes „N“ auf dem Verlauf; „© Alexander Mate“ in den Einstellungen |
| `b6224c5` | Tab-Reihenfolge: Ziehen repariert (draggable/dropDestination statt onMove) |
| `2c72286` | File Tools heißt Quick Tools und nimmt Text/Links an (u. a. „In Later speichern“); Kalender-Tab mit Ankündigung im Notch |
| `d3f21fb` | Kalender: Monatsübersicht mit KW, Auswahl in die Einstellungen verschoben; Menüleisten-Symbol „N“ |
| `a5c8c3a` | Tabs in den Einstellungen ein- und ausschalten |
| `4da9397` | Mehr Abstand zwischen Tab-Leiste und Inhalt (12 pt), Notch 346 pt hoch |
| `715ddde` | Tab-Leiste linksbündig, Symbole springen beim Wechseln nicht mehr |
| `f77262a` | Leistung: Drag-Timer nur bei gedrückter Maustaste, Kalender-Abfragen zwischengespeichert, Zwischenablage-Bilder verkleinert geladen |
| `94b1c28` | DMG zum Weitergeben: `scripts/make-dmg.sh`, Universal-Build, Installationshinweis |
| `e139cab` | Vorstellungsvideo: `scripts/make-video.sh` (Aufnahme mit Beispieldaten, Titel, Untertitel, echter Datei-Drag) |
| `80c259a` | Live-Anzeige im zugeklappten Notch: 13 pt Abstand zum Rand (Symbol und Text gleich), Flügel 72 statt 62 pt |
| `51997eb` | Kabel-Tab nach WhatCable: Anschlüsse, Kabel-E-Marker, Netzteil, Hinweise; `--cable-demo`, `--cable-dump` |
| `ccf0dc1` | Scroll-Tab nach Scroll Reverser: Richtung für Trackpad und Mausrad getrennt (Event-Tap); `--scroll-selftest`, `--scroll-tap-selftest` |
| `d282619` | Scroll-Tab: Hinweis „Idee nach Scroll Reverser“ aus der Oberfläche entfernt (steht weiter im README) |
| `246c4de` | Leistungsprüfung mit Kabel- und Scroll-Tab: keine Engstelle gefunden, Messwerkzeug `--perf-selftest` |
| `e0df5e5` | Kalender: Monatsübersicht und „Nächste 7 Tage“ 6 pt tiefer (Klickpunkte im Video angepasst) |
| `cee7f68` | Kabel-Tab mit WhatCable/CablePeek abgeglichen: Anschlüsse über `IOPort`, Netzteil auch unter „Power In“, Ladewarnung nur bei Vertrag an der Kabelgrenze, USB-Geräte mit Geschwindigkeit, Kabellänge |
| `729b6ed` | Hintergrundgeräusche-Tab: 16 Klänge von macOS, nahtlose Schleife, Lautstärke, Timer, Anzeige im Notch; `shortTitle` für Tabs |
| `2c2ea15` | Hintergrundgeräusche: Symbol und Name mittig in den Kacheln, alle Kacheln gleich hoch |
| `b0526a6` | Leistung: Timer-Tab, Bilder in der Zwischenablage, Musik-Status, Kalender-Laden und Audio-Start optimiert; Tests `--timer-selftest`, `--clipboard-selftest` |
| `ef0eaaf` | Zuklappen läuft ruhiger, der Inhalt schrumpft mit; Messwerkzeug `--anim-selftest` |
| `add2328` | Homebrew: Cask `Casks/notchy.rb`, Anleitung in der README, Release v1.0 mit DMG |
| `00609b0` | Radio-Tab: Sendersuche, gemerkte Sender, Lautsprecherwahl, AirPlay; Tab-Leiste enger (2 pt) für 12 Tabs; `--radio-demo`, `--radio-selftest` |
| `7ba2ec5`, `a603b39` | Version 1.1 (Radio), Release v1.1 mit DMG und Cask; Debug-Infos mit lokalen Pfaden werden beim Bauen entfernt (in v1.0 noch enthalten, Release v1.0 deshalb am 1.1.2027 auf GitHub gelöscht; Tag `v1.0` bleibt, Sicherung lokal in `build/`) |
| `3179afc` | Radio: Lautsprecher als anklickbare Liste statt Dropdown, letzte Zeile öffnet die AirPlay-Auswahl |
| `edb92a2` | Version 1.2 (Lautsprecherliste), Release v1.2 mit DMG und Cask |
| `10dc84e` | Tab „Hintergrundgeräusche“ (kurz „Geräusche“) heißt überall „Ambient“ |
| `d25b134` | Version 1.3 (Tab „Ambient“), Release v1.3 mit DMG und Cask |
| `ad5ead1` | Radio: Eintrag „Wie der Mac“ entfernt, Haken zeigt auch AirPlay an, Klick auf den Mac-Lautsprecher beendet AirPlay |
| `53286a5` | Version 1.4 (kürzere Lautsprecherliste), Release v1.4 mit DMG und Cask |

## 10. Offene Fragen an den Nutzer

_Antworten hier eintragen, damit sie in jeder Sitzung bekannt sind. Fragen 2, 3 und 5 will der
Nutzer später beantworten._

1. ~~**Zielgerät**~~ → beantwortet 6.12.2026: vorerst **nur das MacBook Air M4
   (macOS 27.2), ohne externen Monitor**. Pille und Mehrbildschirm-Fälle haben keine
   Priorität.
2. **Ungetestetes:** Funktionieren Musik (inkl. Tidal), Timer-Knöpfe und -Mitteilung,
   Quick Tools (Optionsansicht, AirDrop) und die Mausbedienung im neuen Editor? →
3. **Nächste Schritte:** Was steht als Nächstes an (neue Tabs, Verbesserungen, Fehler)? →
4. ~~**Kopfzeile**~~ → beantwortet 6.12.2026: zweizeilig nach Vorlage des Nutzers (Titel
   fett neben der Kamera, Tab-Leiste mit Kapsel für den aktiven Tab darunter).
5. **Tastenkürzel:** Gewünscht, z. B. für Screenshot oder Notch öffnen? Welche? →
