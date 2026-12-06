#!/usr/bin/env bash
# Baut Notchy für Apple Silicon und Intel und packt es in ein DMG zum Weitergeben.
#
#   scripts/make-dmg.sh           # → build/Notchy-<Version>.dmg
#
# Inhalt: Notchy.app, Verknüpfung zu „Programme“ und „Installation.txt“.
# Signiert wird wie in build.sh (Zertifikat „Notchy Dev“, sonst ad-hoc). Ohne
# Apple-Developer-ID ist die App nicht notarisiert: Beim ersten Start blockiert
# Gatekeeper sie, Installation.txt erklärt den Weg über die Systemeinstellungen.
set -euo pipefail

cd "$(dirname "$0")/.."

scripts/build.sh --universal

APP="build/Notchy.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Notchy-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

echo "▸ Stelle DMG-Inhalt zusammen"
ditto "$APP" "$STAGE/Notchy.app"
ln -s /Applications "$STAGE/Programme"
cat > "$STAGE/Installation.txt" <<'TXT'
Notchy – Installation
=====================

Voraussetzung: macOS 14 (Sonoma) oder neuer, am besten ein MacBook mit Notch.

1. „Notchy“ auf den Ordner „Programme“ ziehen.
2. Notchy aus dem Programme-Ordner starten.

Beim ersten Start meldet macOS, dass Notchy nicht geöffnet werden kann, weil
die App nicht von Apple geprüft (notarisiert) ist. So geht es trotzdem:

3. Die Meldung mit „Fertig“ schließen.
4. Systemeinstellungen → Datenschutz & Sicherheit öffnen, nach unten scrollen
   und bei „Notchy wurde blockiert …“ auf „Dennoch öffnen“ klicken.
5. Notchy noch einmal starten und „Dennoch öffnen“ bestätigen.

Danach startet Notchy normal. Notchy hat kein Dock-Symbol: Es sitzt am Notch
oben in der Mitte und in der Menüleiste („N“). Über das Menüleisten-Symbol
erreicht man die Einstellungen und „Beim Login starten“.

Einige Tabs fragen beim ersten Benutzen nach Berechtigungen (Bildschirmaufnahme,
Erinnerungen, Kalender, Automation für Musik). Die lassen sich jederzeit in
Systemeinstellungen → Datenschutz & Sicherheit ändern.
TXT

echo "▸ Erzeuge $DMG"
rm -f "$DMG"
hdiutil create -volname "Notchy $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null

IDENTITY="${NOTCHY_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Notchy Dev"'; then
    IDENTITY="Notchy Dev"
fi
if [[ -n "$IDENTITY" ]]; then
    codesign --force --sign "$IDENTITY" "$DMG"
fi

echo "✓ Fertig: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
