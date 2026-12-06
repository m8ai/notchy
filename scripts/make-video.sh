#!/usr/bin/env bash
# Nimmt das Vorstellungsvideo auf: build/Notchy-Vorstellung.mp4 (1080p, ca. 56 s, ohne Ton).
#
#   scripts/make-video.sh          # aufnehmen
#   scripts/make-video.sh --dry    # Probelauf ohne Aufnahme, Screenshots nach build/video-dry/
#
# Während des Laufs (gut 1 Minute) Maus und Tastatur nicht benutzen: Das Skript steuert die
# Maus. Ein eigener Hintergrund verdeckt Fenster und Menüleiste, fängt Fehlklicks ab und zeigt
# Titel und Untertitel. Ablauf und Klickpunkte: scripts/make-video.swift.
#
# Notchy läuft dabei mit Beispieldaten (--calendar-demo --later-demo). Die Einstellungen werden
# vorher gesichert und danach exakt wiederhergestellt, der Demo-Timer wird abgebrochen.
# Braucht die Berechtigung „Bildschirm- & Systemaudioaufnahme“ für das Terminal.
set -euo pipefail

cd "$(dirname "$0")/.."

MODE=record
case "${1:-}" in
    --dry) MODE=dry ;;
    "") ;;
    *) echo "Unbekannte Option: $1" >&2; exit 1 ;;
esac

DOMAIN=com.m8ai.notchy
OUT="$PWD/build/Notchy-Vorstellung.mp4"

# Ein laufender oder pausierter Timer würde vom Demo-Timer ersetzt und abgebrochen
if defaults read "$DOMAIN" timerEnd >/dev/null 2>&1 || defaults read "$DOMAIN" timerPausedRemaining >/dev/null 2>&1; then
    echo "In Notchy läuft ein Timer. Bitte erst beenden, dann erneut starten." >&2
    exit 1
fi

if [[ -z "${DEVELOPER_DIR:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* ]]; then
    for xc in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [[ -d "$xc/Contents/Developer" ]]; then
            export DEVELOPER_DIR="$xc/Contents/Developer"
            break
        fi
    done
fi

[[ -d build/Notchy.app ]] || scripts/build.sh

WORK="$(mktemp -d)"
echo "▸ Übersetze scripts/make-video.swift"
swiftc -O scripts/make-video.swift -o "$WORK/make-video"

stop_notchy() {
    pkill -x Notchy 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Notchy >/dev/null || break; sleep 0.2; done
}

echo "▸ Sichere Einstellungen"
defaults export "$DOMAIN" "$WORK/defaults.plist"

restore() {
    echo "▸ Stelle Einstellungen wieder her und starte Notchy normal"
    stop_notchy
    defaults delete "$DOMAIN" 2>/dev/null || true
    defaults import "$DOMAIN" "$WORK/defaults.plist"
    open build/Notchy.app
    rm -rf "$WORK"
}
trap restore EXIT

stop_notchy
defaults write "$DOMAIN" selectedTab later
defaults write "$DOMAIN" timerDuration 300
open build/Notchy.app --args --calendar-demo --later-demo
sleep 4

echo "▸ $([[ $MODE == dry ]] && echo Probelauf || echo Aufnahme) läuft (gut 1 Minute) – bitte Maus und Tastatur nicht benutzen"
"$WORK/make-video" "$MODE" Support/AppIcon-1024.png "$OUT" "$WORK"

if [[ "$MODE" == dry ]]; then
    rm -rf build/video-dry
    mkdir -p build/video-dry
    cp "$WORK"/dry-*.png "$WORK"/cleanup-*.png build/video-dry/ 2>/dev/null || true
    echo "✓ Screenshots: build/video-dry/"
else
    echo "✓ Fertig: build/Notchy-Vorstellung.mp4 ($(du -h "$OUT" | cut -f1 | tr -d ' '))"
fi
