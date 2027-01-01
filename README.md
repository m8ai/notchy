# Notchy

<img src="Support/AppIcon-1024.png" width="96" alt="Notchy-Icon">

**Everything you need, right at the notch.** · Version 1.3

Ein schwarzer Bereich um die MacBook-Notch, der sich beim Überfahren mit der Maus
aufklappt und Alltags-Tools in Tabs enthält. Privates Projekt, kein App Store.

- Swift + SwiftUI, macOS 14+, keine Fremdbibliotheken
- Kein Dock-Icon, nur ein Menüleisten-Symbol („N“ wie im App-Icon: Einstellungen, Beim Login starten, Beenden)
- Auf Bildschirmen ohne Notch erscheint oben mittig eine schwarze Pille

## Stand

| Tab | Status |
| --- | --- |
| Notch-Fenster (Auf-/Zuklappen, Pille ohne Notch, Anheften) | ✅ |
| Zwischenablage (50 Einträge, Text + Bilder, Suche, bleibt erhalten) | ✅ |
| Screenshot + Editor (Markieren, Weichzeichnen, Verschönern, Export) | ✅ |
| Quick Tools (Dateien: Konvertieren, Resize, Komprimieren, Text kopieren, PDF, AirDrop, ZIP; Text/Links: Later, Kopieren, Öffnen, AirDrop) | ✅ Dateien · 🆕 Text/Links |
| Kalender (Monatsübersicht mit KW, nächste 7 Tage, Videocall beitreten, Ankündigung im Notch) | 🆕 |
| Erinnerungen (anzeigen, abhaken, neu anlegen) | ✅ |
| Musik (Apple Music, Spotify, Tidal) | ✅ |
| Timer (mit Restzeit im zugeklappten Notch) | ✅ |
| Later (Links, Notizen, Ideen mit Suche und Tags) | 🆕 |
| Kabel (was steckt in welchem USB-C-Anschluss, was kann das Kabel, wie wird geladen) | 🆕 |
| Scrollen (Scrollrichtung für Trackpad und Mausrad getrennt) | 🆕 |
| Ambient (die 16 Hintergrundgeräusche von macOS, mit Lautstärke und Timer) | 🆕 |
| Radio (Webradio mit Sendersuche, eigener Lautsprecher, AirPlay) | ✅ |

## Installieren mit Homebrew

```bash
brew tap m8ai/notchy https://github.com/m8ai/notchy
brew trust --cask m8ai/notchy/notchy
brew install --cask m8ai/notchy/notchy
```

Liegt Notchy schon unter „Programme“, beim Installieren `--force` ergänzen. Aktualisieren mit
`brew upgrade --cask notchy`, entfernen mit `brew uninstall --cask notchy` (Daten bleiben
erhalten, mit `--zap` werden auch sie gelöscht).

Blockiert macOS den ersten Start: Systemeinstellungen → Datenschutz & Sicherheit →
„Dennoch öffnen“ (die App ist nicht notarisiert).

### Neue Version veröffentlichen

1. `CFBundleShortVersionString` in `Support/Info.plist` erhöhen und `scripts/make-dmg.sh` ausführen.
2. Neue Versionsnummer committen und pushen, dann
   `gh release create v<Version> build/Notchy-<Version>.dmg --title "Notchy <Version>"`
3. Erst danach in `Casks/notchy.rb` `version` und `sha256` (`shasum -a 256 build/Notchy-<Version>.dmg`)
   eintragen, committen und pushen. So zeigt der Cask nie auf einen fehlenden Download.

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
scripts/build.sh --universal        # Apple Silicon + Intel
```

Nur kompilieren (ohne .app):

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build
```

## Weitergeben (DMG)

```bash
scripts/make-dmg.sh
```

Baut Notchy für Apple Silicon und Intel und legt `build/Notchy-<Version>.dmg` an (etwa
4 MB). Darin liegen die App, eine Verknüpfung zu „Programme“ und `Installation.txt`.

Ohne kostenpflichtigen Apple-Developer-Account ist die App **nicht notarisiert**.
Beim ersten Start blockiert macOS sie deshalb. Empfänger öffnen sie einmalig über
Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“. So steht es auch in
`Installation.txt`. Mit einer Developer ID ließe sich das DMG signieren und notarisieren
(`codesign --options runtime`, `xcrun notarytool`, `xcrun stapler`). Dann entfällt der
Schritt.

## Vorstellungsvideo

```bash
scripts/make-video.sh          # nimmt build/Notchy-Vorstellung.mp4 auf (1080p, ca. 56 s, ohne Ton)
scripts/make-video.sh --dry    # Probelauf: nur Screenshots nach build/video-dry/
```

Das Skript zeigt Notchy mit Beispieldaten (Later, Timer, Kalender, Quick Tools per echtem
Datei-Drag) mit Titeln und Untertiteln. Während des Laufs (gut 1 Minute) Maus und Tastatur
nicht benutzen, denn das Skript steuert die Maus. Ein eigener Hintergrund verdeckt Fenster
und Menüleiste. Ist er nicht sichtbar (z. B. wenn eine App im Vollbild läuft), bricht das
Skript ab, ohne etwas zu speichern. Die Einstellungen werden vorher gesichert und danach
wiederhergestellt. Der Demo-Timer wird am Ende abgebrochen. Die Klickpunkte in
`scripts/make-video.swift` sind auf das MacBook Air 13" und das aktuelle Layout abgestimmt.

## Starten

```bash
open build/Notchy.app
```

Oder nach `--install` normal über Spotlight/Launchpad. Für „Beim Login starten“
sollte die App in `/Applications` liegen (`scripts/build.sh --install`).

Bedienung:

- Maus auf die Notch bzw. die Pille bewegen, um aufzuklappen
- Maus aus dem Bereich bewegen, um zuzuklappen
- Oben neben der Kamera steht der aktuelle Tab, darunter die Tab-Leiste zum Wechseln
- 📌 oben rechts: bleibt offen, bis du es wieder löst
- ⚙︎ oder Menüleisten-Symbol → Einstellungen (Login-Start, Verzögerung beim Aufklappen,
  Tabs, Kalender-Auswahl und -Ankündigung, Verlauf löschen).
- **Tabs** in den Einstellungen: Haken = Tab ist im Notch sichtbar (mindestens einer bleibt
  an). Reihenfolge per Ziehen oder mit den Pfeilen. „Zurücksetzen“ stellt Reihenfolge und
  Auswahl wieder her. Ausgeschaltete Tabs arbeiten auch nicht im Hintergrund: ohne
  Zwischenablage kein Verlauf, ohne Kalender keine Ankündigung, ohne Quick Tools öffnet
  Ziehen den Notch nicht.

### Screenshot

1. Tab „Screenshot“ öffnen und **Bereich**, **Fenster** oder **Bildschirm** wählen.
   Der Notch klappt zu, dann wie gewohnt mit ⌘⇧4 auswählen (Leertaste wechselt zur
   Fensterauswahl, Esc bricht ab).
2. Danach öffnet sich der Editor (siehe unten).
3. Unter „Zuletzt“ stehen die letzten 12 Original-Aufnahmen. Klick öffnet sie erneut
   im Editor, Rechtsklick bietet Kopieren, Im Finder zeigen und Löschen.

### Screenshot-Editor

**Werkzeugleiste**

| Werkzeug | Bedienung |
| --- | --- |
| Auswählen | Markierung anklicken und ziehen; ⌫ löscht sie; Farbe/Stärke wählen ändert sie |
| Pfeil, Linie, Rechteck, Ellipse | ziehen |
| Stift, Textmarker | freihand ziehen (Textmarker halbtransparent, zum Hervorheben) |
| Text | klicken, tippen, Enter |
| Nummer | klicken setzt fortlaufende Nummern ①②③ |
| Weichzeichnen, Verpixeln | Bereich ziehen, z. B. für Passwörter oder Namen |
| Zuschneiden | Bereich ziehen, der übrig bleiben soll |

Dazu 9 Farben und die Stärke S/M/L (gilt auch für Text- und Nummerngröße).
⌘Z widerruft, ⇧⌘Z wiederholt, beides auch für Zuschnitt und Verschieben.

**Seitenleiste „Verschönern“**

- **Format:** Passend, 16:9 (X, YouTube), Quadrat, 4:5 (Instagram), 9:16 (Story),
  1,91:1 (LinkedIn). Der Screenshot wird mittig auf eine Fläche in diesem Format gesetzt.
- **Hintergrund:** Kein Hintergrund (reiner Screenshot), Transparent, neun Verläufe
  oder eine eigene Farbe.
- **Screenshot:** Abstand, Ecken, Schatten, Neigung (3D) und Fensterrahmen mit den drei
  Fensterpunkten. Der Rahmen wird automatisch hell oder dunkel, passend zum Screenshot.
  Diese Regler gelten nur mit Hintergrund.
- **Export:** PNG oder JPEG (Transparenz wird bei JPEG weiß), 1x oder 2x (Retina).

Die Einstellungen bleiben für den nächsten Screenshot erhalten.

**Kopfzeile:** Exportgröße in Pixeln, Teilen, Sichern … (⌘S), Kopieren (⌘C, immer als
PNG) und **Kopieren & schließen** (⌘↩). Mit **Bild ziehen** unten rechts ziehst du das
fertige Bild direkt in eine andere App oder in den Finder.

### Quick Tools

(früher „File Tools“)

**Dateien**

1. Datei(en) oder einen Ordner auf den Notch ziehen. Er klappt auf und springt in den
   Tab „Quick Tools“. Alternativ „Dateien auswählen …“ im Tab. Weitere Dateien lassen
   sich dazuziehen.
2. Aktion wählen. Aktionen, die zu keiner der Dateien passen, sind ausgegraut. Passen
   nur einige Dateien, werden die übrigen übersprungen, mit Hinweis.
3. Ergebnisse landen **neben dem Original**, oder in „Downloads“, wenn der Ordner
   schreibgeschützt ist. Nichts wird überschrieben (sonst „Name 2“). Klick auf ein
   Ergebnis zeigt es im Finder, du kannst es auch direkt herausziehen.
4. „Weitere Aktion“ wendet eine andere Aktion auf dieselben Dateien an, „Neue Dateien“
   leert die Auswahl.

| Aktion | Für | Was passiert |
| --- | --- | --- |
| Konvertieren | Bilder (auch WebP, TIFF, GIF als Quelle) | nach PNG, JPG oder HEIC. Transparenz wird bei JPG weiß. |
| Resize | Bilder | längere Seite auf 50 %, 75 %, 1920, 1280 oder 800 px, nie größer als das Original. Name z. B. „Foto (1920×1280).jpg“ |
| Komprimieren | Bilder, PDFs | Stärke Leicht/Mittel/Stark. JPG/HEIC bleiben im Format, andere Bilder werden JPG (mit Transparenz HEIC). „Stark“ verkleinert zusätzlich auf max. 2560 px. PDFs: Bilder als JPEG in Bildschirmauflösung. Zeigt die Ersparnis an. |
| Text kopieren | Bilder, PDFs, Text/RTF/Word | Texterkennung (Deutsch + Englisch) für Bilder und gescannte PDFs, sonst den enthaltenen Text. Ergebnis in der Zwischenablage. |
| PDF erstellen | Bilder, PDFs | ein PDF in der gezogenen Reihenfolge, Bilder je auf einer A4-Seite (quer bei Querformat) |
| AirDrop | alle | öffnet das AirDrop-Fenster mit den Dateien |
| ZIP | alle, auch Ordner | wie „Komprimieren“ im Finder: „Name.zip“ bzw. „Archiv.zip“ |

Alles läuft mit Bordmitteln von macOS (ImageIO, Vision, PDFKit, `ditto`), ohne
zusätzliche Programme.

**Text und Links**

Markierten Text oder einen Link (z. B. aus der Adressleiste des Browsers) auf den Notch
ziehen. Er klappt mit Quick Tools auf und bietet an:

| Aktion | Was passiert |
| --- | --- |
| In Later speichern | wie eine Eingabe im Later-Tab: `#tags` werden erkannt, Links bekommen ihren Seitentitel. Danach führt „Later öffnen“ direkt dorthin. |
| Kopieren | in die Zwischenablage |
| Im Browser öffnen | nur bei Links |
| AirDrop | schickt den Link bzw. Text per AirDrop |

### Kalender

- Links eine **Monatsübersicht** mit Kalenderwochen (ISO, Woche beginnt Montag). Heute
  ist rot markiert, farbige Punkte zeigen Tage mit Terminen (je Kalender einer). ‹ › blättert,
  „Heute“ springt zurück. Klick auf einen Tag zeigt rechts dessen Termine (auch vergangene),
  nochmal klicken oder ✕ zeigt wieder die nächsten 7 Tage.
- Rechts die Termine der nächsten 7 Tage, nach Tagen gruppiert (Heute, Morgen, …),
  ganztägige zuerst. Vorbei ist vorbei: beendete Termine verschwinden, abgelehnte
  Einladungen werden nicht gezeigt.
- Laufende Termine sind hervorgehoben („jetzt · noch 20 Min“), bald beginnende zeigen
  „in 8 Min“.
- **Beitreten:** Steht ein Link zu Zoom, Teams, Google Meet, Webex, FaceTime, Whereby
  oder Jitsi in Ort, URL oder Notizen, erscheint ein Kamera-Knopf 📹 (grün, wenn der
  Termin gleich beginnt).
- **Ankündigung im Notch:** 15 Minuten vor einem Termin wird der zugeklappte Notch breiter
  und zeigt „in 12 Min“ (bis 5 Minuten nach Beginn „jetzt“). Ein laufender Timer hat
  Vorrang. Abschaltbar in den Einstellungen.
- Klick auf einen Termin öffnet ihn in der Kalender-App. **Welche Kalender** gezeigt
  werden, stellst du in den Einstellungen unter „Kalender“ ein.
- Notchy liest Termine nur, es ändert oder legt keine an.

### Erinnerungen

- Oben links die Liste wählen („Alle Listen“ oder eine einzelne). Neue Erinnerungen
  landen in der gewählten Liste, bei „Alle Listen“ in deiner Standardliste.
- Neue Erinnerung: Text eintippen, optional über 📅 ein Datum wählen (Heute, Morgen,
  Nächste Woche), Enter.
- Kreis anklicken = erledigt. Der Eintrag bleibt 2,5 s durchgestrichen stehen,
  ein zweiter Klick nimmt das zurück.
- Sortierung: Fällige zuerst (Überfälliges rot), dann nach Priorität, dann in
  Anlage-Reihenfolge.
- Rechtsklick: Erledigt, In Erinnerungen-App öffnen, Löschen. Löschen geht auch über
  den Papierkorb beim Überfahren.
- Änderungen aus der Erinnerungen-App oder vom iPhone erscheinen automatisch.

### Musik

- Zeigt Cover, Titel, Interpret, Album und Fortschritt des Players, der gerade
  spielt. Laufen mehrere, wählst du oben „Automatisch“ oder einen bestimmten Player.
- Steuerung: ⏮ Zurück, ⏯ Wiedergabe/Pause, ⏭ Weiter.
- Läuft kein Player, gibt es Knöpfe zum Starten von Apple Music, Spotify und Tidal.
- **Apple Music und Spotify** werden per AppleScript gesteuert. Titelwechsel kommen
  sofort über die Benachrichtigungen der Apps.
- **Tidal** hat keine Skript-Schnittstelle. Notchy liest den Titel aus dem
  Fenstertitel („Titel - Interpret“) und steuert über die Medientasten. Die gehen an
  die App, die zuletzt abgespielt hat. Fortschritt, Cover und Album gibt es bei Tidal
  nicht, und Play/Pause zeigt ein neutrales ⏯ statt des genauen Zustands.

### Timer

- Dauer wählen: Schnellwahl (1–60 min), −/+ am Ring (je 1 Minute) oder eigene Zeit
  eintippen, z. B. `7` (Minuten), `7:30`, `1:30:00`, `90s`, `1h`. Enter startet.
- Optional eine Bezeichnung („Pizza“), sie erscheint beim Ablauf und in der Mitteilung.
- Während der Timer läuft, wird der **zugeklappte Notch breiter** und zeigt links ⏱
  und rechts die Restzeit (pausiert: ⏸).
- Laufend: Pause/Weiter, +1 Min, Abbrechen.
- Abgelaufen: Ton (ca. 30 s lang), Mitteilung, der Notch klappt auf und bleibt offen.
  „Stopp“ beendet den Alarm, „+1 Min“ und „Nochmal“ starten neu.
- Ein laufender Timer übersteht Ruhezustand und Neustart von Notchy.

### Later

Links, Notizen und Ideen für später merken und per Suche oder Tag wiederfinden.

- Oben eintippen oder einfügen, Enter merkt es. `#wörter` werden zu Tags, z. B.
  `Guter Artikel https://example.com #lesen #swift`.
- Die Art wird automatisch erkannt: Steht genau eine Adresse drin, wird es ein **Link**
  (der Text daneben wird zum Titel), sonst eine **Notiz**. Mit den drei Symbolen links
  (🔗 Link, Notiz, 💡 Idee) lässt sich die Art fest wählen, nochmal klicken = automatisch.
- Bei Links ohne eigenen Titel lädt Notchy den Seitentitel (LinkPresentation, ohne Bilder).
- Links oder Text auf den Notch ziehen öffnet Quick Tools, dort „In Later speichern“.
  Direkt auf den geöffneten Later-Tab gezogen, wird es sofort gemerkt.
- Suche durchsucht Titel, Text und Tags; `#tag` in der Suche sucht nur in Tags. Tag-Chips
  filtern, „Alle“ rechts filtert nach Art.
- Klick auf einen Link öffnet ihn im Browser, Klick auf eine Notiz/Idee öffnet sie zum
  Bearbeiten. Beim Überfahren: Öffnen, Kopieren, Bearbeiten, Löschen (mit Rückgängig).
- Im Bearbeiten-Modus: Art, Adresse/Titel bzw. Text, Tags; ⌘↩ sichert, Esc bricht ab.

### Kabel

Zeigt für jeden USB-C- und den MagSafe-Anschluss, was gerade angeschlossen ist und was das
Kabel kann. Die Idee stammt von [WhatCable](https://github.com/darrylmorley/whatcable)
und [CablePeek](https://github.com/diegobruegger-prog/cablepeek) (beide MIT); Notchy liest
dieselben Daten aus der IORegistry, ganz ohne Berechtigung.

- Links die Anschlüsse (grün = belegt, ⚠️ = Hinweis), rechts die Einzelheiten.
- **Kabel** (aus dem E-Marker-Chip): Datenrate (USB 2.0 bis 80 Gbit/s), Ladeleistung
  (60/100/240 W), aktiv oder passiv, ungefähre Länge, Hersteller des Chips,
  USB-IF-Zertifizierung.
- **USB-Geräte:** Name, Hersteller und tatsächliche Geschwindigkeit, auch hinter Hubs
  (dann höchstens so schnell wie der Hub). Orange: Das Gerät kann USB 3, läuft aber nur
  mit USB 2.0.
  Kabel ohne E-Marker sind meist einfache USB-2.0-Kabel bis 60 W.
- **Netzteil:** höchste und aktuell ausgehandelte Leistung, alle Spannungsstufen (die
  genutzte grün), Akkustand (lädt / voll).
- **Gerät:** Art (Netzteil, Hub/Dock, USB-Gerät) und Hersteller, wenn es sich meldet.
- **Verbindung:** USB 2, USB 3, Thunderbolt, DisplayPort.
- **Hinweise:** „Kabel bremst das Laden“ (nur wenn das Netzteil mehr könnte und die
  ausgehandelte Leistung an der Grenze des Kabels liegt, auch bei Kabeln ohne E-Marker),
  Gerät läuft nur mit USB 2.0 (mit Ursache: Kabel, einfaches Ladekabel oder Stecker/Hub),
  Überstrom.
- Nur auf Macs mit Apple-Chip. Gelesen wird nur, solange der Tab offen ist (alle 1,5 s).

### Scrollen

macOS hat nur eine Einstellung „Natürliches Scrollen“ für Trackpad und Maus zusammen. Der
Tab trennt beides, wie [Scroll Reverser](https://github.com/pilotmoon/Scroll-Reverser)
(Apache 2.0).

- Schalter „Scrollrichtung anpassen“, dann je Gerät **Natürlich** (Inhalt folgt den
  Fingern) oder **Klassisch** (Rad nach unten = Seite nach unten). Voreinstellung:
  Trackpad natürlich, Mausrad klassisch.
- „Waagerecht genauso umkehren“ gilt auch für seitliches Scrollen.
- Unterschieden wird an der Art der Ereignisse: Trackpad und Magic Mouse scrollen
  stufenlos, ein Mausrad in Rastern. Die Magic Mouse zählt deshalb zum Trackpad.
- Braucht **Bedienungshilfen**. Beim Einschalten fragt macOS nach, sonst im Tab
  „Erlauben“ oder „Einstellungen“.
- Läuft im Hintergrund weiter, auch wenn der Notch zu ist. Wird der Tab in den
  Einstellungen ausgeschaltet, gilt wieder die Systemeinstellung.

### Ambient

Die Klänge aus Bedienungshilfen → Audio → Hintergrundgeräusche, direkt im Notch.

- 16 Klänge mit den Namen von macOS: helles, ausgewogenes und dunkles Rauschen, Ozean,
  Regen, Regen auf dem Dach, Fluss, Nacht, Ruhige Nacht, Feuer, Dampf, Gespräche im
  Hintergrund, Flugzeug, Bahn, Bus, Boot.
- Klick auf eine Kachel spielt den Klang (ein anderer wird übergeblendet), nochmal
  klicken hält an. Links: Abspielen/Anhalten, Lautstärke, „Stoppen nach“ (15 Min bis
  2 Std, blendet dann aus).
- Läuft weiter, wenn der Notch zuklappt; dort stehen dann Symbol und Name.
- Notchy spielt die Klangdateien von macOS selbst ab (nahtlose Schleife). Die
  Systemfunktion und das Kontrollzentrum bleiben davon unberührt.

### Radio

Webradio hören, auf Wunsch auf einem anderen Lautsprecher als der übrige Ton des Macs.

- **Sender:** Oben suchen und mit dem Stern merken; gemerkte Sender stehen als Kacheln
  bereit. „Beliebt“ zeigt die meistgehörten Sender deines Landes. Statt eines Namens
  kannst du auch eine Stream-Adresse (`https://…`) einfügen.
- **Abspielen:** Klick auf eine Kachel oder einen Treffer, nochmal klicken hält an. Läuft
  weiter, wenn der Notch zuklappt; dort steht dann der Sendername. Titel und Interpret
  erscheinen, wenn der Sender sie mitschickt.
- **Lautsprecher:** Die Liste zeigt die Geräte am Mac zum direkten Anklicken, meist nur
  „Mac-Lautsprecher“; Kopfhörer oder Monitore kommen beim Verbinden dazu. Die letzte Zeile
  („HomePod, Sonos …“) öffnet die AirPlay-Auswahl von macOS. Zurück zum Mac geht es mit
  einem Klick auf das Gerät; das Radio verbindet sich dabei kurz neu.
- Wird der benutzte Lautsprecher am Mac getrennt oder geht der Mac schlafen, hält das Radio an.
  Radio und Hintergrundgeräusche laufen nicht gleichzeitig.
- **Datenschutz:** Die Suche läuft über das freie Verzeichnis
  [radio-browser.info](https://www.radio-browser.info). Dorthin gehen nur der Suchbegriff
  bzw. das Land. Gemerkte Sender bleiben auf dem Mac.

### Versteckte Testoptionen

```bash
open build/Notchy.app --args --pin-open                    # Notch angeheftet offen starten
open build/Notchy.app --args --open-settings               # Einstellungen öffnen
open build/Notchy.app --args --open-editor ~/Bild.png      # Bild direkt im Editor öffnen
build/Notchy.app/Contents/MacOS/Notchy --editor-selftest ein.png aus.png   # Editor-Export testen (schlicht, verschönert, JPEG)
open build/Notchy.app --args --timer 10s                    # Timer starten
open build/Notchy.app --args --pin-open -selectedTab filetools --stage a.jpg b.pdf   # Dateien ablegen
build/Notchy.app/Contents/MacOS/Notchy -fileToolsConvertFormat heic --filetool convert a.png   # Aktion testen
open build/Notchy.app --args --pin-open -selectedTab filetools --stage-text "https://swift.org #swift"   # Text/Link ablegen
open build/Notchy.app --args --pin-open -selectedTab calendar --calendar-demo   # Kalender mit Beispielterminen (liest nichts)
open build/Notchy.app --args --pin-open -selectedTab later --later-demo   # Later mit Beispieldaten (speichert nichts)
build/Notchy.app/Contents/MacOS/Notchy --later-parse "Text https://a.com #tag"     # Schnelleingabe auswerten
build/Notchy.app/Contents/MacOS/Notchy --later-add "https://swift.org #swift"     # Merken + Titel laden (speichert nichts)
open build/Notchy.app --args --pin-open -selectedTab cable --cable-demo   # Kabel-Tab mit Beispielanschlüssen
build/Notchy.app/Contents/MacOS/Notchy --cable-dump                       # Anschlüsse auslesen und ausgeben
build/Notchy.app/Contents/MacOS/Notchy --scroll-selftest                  # Umkehr an künstlichen Ereignissen prüfen
build/Notchy.app/Contents/MacOS/Notchy --scroll-tap-selftest              # Tap echt prüfen (scrollt 1 Zeile hin und zurück)
build/Notchy.app/Contents/MacOS/Notchy --perf-selftest                    # Laufzeit häufiger Abfragen messen
build/Notchy.app/Contents/MacOS/Notchy --timer-selftest                  # Sekundentakt, Pause und Ablauf des Timers prüfen
build/Notchy.app/Contents/MacOS/Notchy --clipboard-selftest              # Verlauf mit eigener Zwischenablage prüfen
build/Notchy.app/Contents/MacOS/Notchy --ambient-selftest                 # alle Hintergrundgeräusche laden, Schleifenübergang prüfen
open build/Notchy.app --args --pin-open -selectedTab ambient --ambient Rain -ambientVolume 0   # Wiedergabe lautlos starten
build/Notchy.app/Contents/MacOS/Notchy --radio-selftest -ambientVolume 0   # Radio stumm prüfen (Suche, Wiedergabe, Lautsprecher, Fehler)
open build/Notchy.app --args --pin-open -selectedTab radio --radio-demo   # Radio mit Beispielsendern (speichert nichts)
```

## Berechtigungen

| Funktion | Berechtigung | Wo |
| --- | --- | --- |
| Notch, Zwischenablage, Quick Tools, Later, Kabel, Ambient, Radio | keine | – |
| Kalender | Kalender (Vollzugriff) | Im Tab auf „Zugriff erlauben“ klicken. Sonst: Datenschutz & Sicherheit → Kalender → Notchy → „Vollzugriff“ |
| Timer | Mitteilungen (optional) | Wird beim ersten Start eines Timers abgefragt. Ohne Erlaubnis gibt es trotzdem Ton und den aufgeklappten Notch. |
| Screenshot | Bildschirm- & Systemaudioaufnahme | Beim ersten Screenshot fragt macOS nach. Sonst: Banner im Tab → „Erlauben“, bzw. Systemeinstellungen → Datenschutz & Sicherheit → Bildschirm- & Systemaudioaufnahme → Notchy einschalten. **Danach Notchy neu starten** (Button „Neu starten“ im Tab). |
| Erinnerungen | Erinnerungen (Vollzugriff) | Im Tab auf „Zugriff erlauben“ klicken. Sonst: Datenschutz & Sicherheit → Erinnerungen → Notchy → „Vollzugriff“ |
| Musik: Apple Music, Spotify | Automation (Music bzw. Spotify) | Wird beim ersten Öffnen des Tabs abgefragt, während der Player läuft. Sonst: Datenschutz & Sicherheit → Automation → Notchy |
| Scrollen | Bedienungshilfen | Beim Einschalten fragt macOS nach. Sonst: Banner im Tab → „Erlauben“, dann unter Datenschutz & Sicherheit → Bedienungshilfen Notchy einschalten |
| Musik: Tidal | Bedienungshilfen (für Medientasten) + Bildschirmaufnahme (für den Titel aus dem Fenstertitel) | Banner im Tab → „Erlauben“, dann unter Datenschutz & Sicherheit → Bedienungshilfen Notchy einschalten |

Die Maus-Erkennung nutzt globale Maus-Monitore und braucht **keine**
Bedienungshilfen-Berechtigung. Die braucht nur die Tidal-Steuerung.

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
- Later: `~/Library/Application Support/Notchy/Later/items.json`.
- Screenshots (Originale, die letzten 12): `~/Library/Application Support/Notchy/Screenshots/`.
  Bearbeitete Versionen landen nur dort, wo du sie sicherst, bzw. in der Zwischenablage.

## Projektstruktur

```
Package.swift
Support/Info.plist            # Bundle-Infos (Version, LSUIElement, Usage-Texte)
Support/AppIcon.icns          # App-Icon (+ AppIcon-1024.png als Vorschau)
scripts/build.sh              # baut build/Notchy.app
scripts/make-dmg.sh           # baut build/Notchy-<Version>.dmg zum Weitergeben
scripts/make-video.sh         # nimmt das Vorstellungsvideo auf (Ablauf: make-video.swift)
scripts/make-icon.sh          # zeichnet das Icon neu (make-icon.swift)
Sources/Notchy/
  App/                        # Einstieg, Menüleiste, Einstellungen, Login-Item
  Notch/                      # Panel, Geometrie, Form, Maus-Erkennung
  Tabs/
    TabRegistry.swift         # Liste aller Tabs
    Clipboard/                # Zwischenablage-Tab
    Screenshot/               # Aufnahme (screencapture) + Tab
      Editor/                 # Editor-Fenster, Markierungen, Export
    FileTools/                # Quick Tools (Datei- und Text-Aktionen, Bild-/Dokument-Werkzeuge, Tab)
    Calendar/                 # Kalender über EventKit, Ankündigung im Notch
    Reminders/                # Erinnerungen über EventKit
    Music/                    # Musik-Steuerung (AppleScript, Medientasten)
    Timer/                    # Countdown-Timer
    Later/                    # Links, Notizen, Ideen mit Tags
    Cable/                    # USB-C-Anschlüsse, Kabel, Netzteil (IORegistry)
    Scroll/                   # Scrollrichtung je Gerät (Event-Tap)
    Ambient/                  # Hintergrundgeräusche (AVAudioEngine)
    Radio/                    # Webradio (AVPlayer), Sendersuche, Lautsprecher (Core Audio, AirPlay)
```

### Neuen Tab hinzufügen

1. Ordner `Sources/Notchy/Tabs/<Name>/` mit einer SwiftUI-View anlegen.
2. In `Sources/Notchy/Tabs/TabRegistry.swift` einen Eintrag ergänzen:

```swift
NotchTab(id: "beispiel", title: "Beispiel", systemImage: "star") {
    AnyView(BeispielTabView())
},
```

Die Tab-Leiste zeigt das Symbol automatisch an (aktiv mit Namen). Ist der Name zu lang,
gibt `shortTitle:` eine Kurzform für Tab-Leiste und Kopfzeile vor (die Einstellungen
zeigen weiter `title`). Über `NotchViewModel.activity` kann ein
Tab im zugeklappten Notch etwas anzeigen (Symbol + kurzer Text), wie der Timer. Mit `acceptsFileDrops: true` öffnet
sich der Notch beim Darüberziehen von Dateien direkt mit diesem Tab, mit
`acceptsLinkDrops: true` beim Darüberziehen von Links oder Text. Die View bekommt das
`NotchViewModel` als `@EnvironmentObject`, z. B. um den Notch mit
`requestCollapse()` zuzuklappen. Der Inhaltsbereich ist etwa
550 × 250 pt groß.
