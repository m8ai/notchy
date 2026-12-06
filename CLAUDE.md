# Hinweise für Claude

Zuerst **STATUS.md** lesen. Dort stehen Zweck, Absprachen, Umgebung, Architektur,
Teststand, offene Punkte und offene Fragen.

Kurzfassung der wichtigsten Regeln:

- Deutsch in UI, README, Kommentaren, Commits und im Chat.
- Bauen nur mit Xcodes Toolchain: `scripts/build.sh` (setzt `DEVELOPER_DIR` selbst) bzw.
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build`.
- Pro Schritt ein Commit. **Pushen erst nach Rückfrage** („Erst testen oder gleich pushen?“).
  Für den Push muss `/opt/homebrew/bin` im `PATH` sein (gh).
- Keine Fremdbibliotheken, wenn macOS es selbst kann.
- Keine echten Daten des Nutzers zum Testen anfassen. Stattdessen die versteckten
  Startoptionen aus `Sources/Notchy/App/DebugHooks.swift` nutzen und danach aufräumen.
- Neue Tabs: Ordner unter `Sources/Notchy/Tabs/<Name>/` + Eintrag in `TabRegistry.all`.
  Achtung, die Kopfzeile ist fast voll (STATUS.md, Abschnitt 8).
- Neue Berechtigungen: Usage-Text in `Support/Info.plist` + Tabelle in README und STATUS.md.
- **STATUS.md bei jedem Schritt aktualisieren:** Teststand, Verlauf, offene Punkte.
