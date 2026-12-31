#!/usr/bin/env bash
# Baut Notchy als .app-Bundle – ohne Xcode-GUI, nur mit den Command Line Tools.
#
#   scripts/build.sh              # Release-Build nach build/Notchy.app
#   scripts/build.sh --run        # bauen und (neu) starten
#   scripts/build.sh --install    # bauen und nach /Applications kopieren
#   scripts/build.sh --install --run
#   scripts/build.sh --debug      # Debug-Build statt Release
#   scripts/build.sh --universal  # Apple Silicon + Intel (für die Weitergabe, siehe make-dmg.sh)
#
# Signatur: Gibt es im Schlüsselbund ein Code-Signing-Zertifikat namens
# "Notchy Dev" (siehe README), wird damit signiert. Dann bleiben erteilte
# Berechtigungen (Bildschirmaufnahme, Erinnerungen, Automation) über
# Neu-Builds hinweg erhalten. Sonst wird ad-hoc signiert.
# Eigener Name: NOTCHY_SIGN_IDENTITY="Mein Zertifikat" scripts/build.sh
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIG=release
INSTALL=0
RUN=0
ARCH_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --debug)   CONFIG=debug ;;
        --install) INSTALL=1 ;;
        --run)     RUN=1 ;;
        --universal) ARCH_ARGS=(--arch arm64 --arch x86_64) ;;
        -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Unbekannte Option: $arg" >&2; exit 1 ;;
    esac
done

# SwiftUI-Makros (@State, …) liegen nur in Xcodes Toolchain, nicht in den
# Command Line Tools. Zeigt xcode-select auf die CLT, nehmen wir Xcode direkt.
if [[ -z "${DEVELOPER_DIR:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
    for xc in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [[ -d "$xc/Contents/Developer" ]]; then
            export DEVELOPER_DIR="$xc/Contents/Developer"
            break
        fi
    done
fi
[[ -n "${DEVELOPER_DIR:-}" ]] && echo "▸ Toolchain: $DEVELOPER_DIR"

echo "▸ swift build -c $CONFIG ${ARCH_ARGS[*]:-}"
swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"

APP="build/Notchy.app"
echo "▸ Bundle $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Notchy" "$APP/Contents/MacOS/Notchy"
# Debug-Infos entfernen: Sie enthalten Dateipfade dieses Macs (samt Benutzername)
[[ "$CONFIG" == release ]] && xcrun strip -S "$APP/Contents/MacOS/Notchy" 2>/dev/null
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Build-Nummer = Anzahl Commits (falls Git verfügbar)
if BUILD_NO="$(git rev-list --count HEAD 2>/dev/null)"; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NO" "$APP/Contents/Info.plist"
fi

IDENTITY="${NOTCHY_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Notchy Dev"'; then
    IDENTITY="Notchy Dev"
fi
if [[ -n "$IDENTITY" ]]; then
    echo "▸ Signiere mit \"$IDENTITY\""
    codesign --force --sign "$IDENTITY" "$APP"
else
    echo "▸ Signiere ad-hoc (Berechtigungen müssen nach jedem Build neu erteilt werden)"
    codesign --force --sign - "$APP"
fi

if [[ "$INSTALL" == 1 ]]; then
    echo "▸ Installiere nach /Applications/Notchy.app"
    pkill -x Notchy 2>/dev/null || true
    rm -rf /Applications/Notchy.app
    ditto "$APP" /Applications/Notchy.app
    APP="/Applications/Notchy.app"
fi

if [[ "$RUN" == 1 ]]; then
    pkill -x Notchy 2>/dev/null || true
    # kurz warten, bis die alte Instanz beendet ist
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Notchy >/dev/null || break; sleep 0.2; done
    echo "▸ Starte $APP"
    open "$APP"
fi

echo "✓ Fertig: $APP"
