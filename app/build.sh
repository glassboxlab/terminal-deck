#!/bin/sh
# Builds "Terminal Deck.app" on this Mac. Needs Apple's command line tools (xcode-select --install).
#   sh app/build.sh [folder to put it in, default ~/Applications]
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
dest="${1:-$HOME/Applications}/Terminal Deck.app"
version=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$here/package.json" | head -1)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
new="$work/Terminal Deck.app"
mkdir -p "$new/Contents/MacOS" "$new/Contents/Resources"
swiftc -O ${SWIFT_FLAGS:-} -o "$new/Contents/MacOS/TerminalDeck" "$here/app/TerminalDeck.swift"
cp "$here/app/icon.icns" "$here/server/server.py" "$here/server/terminals.py" "$here/server/deck.html" "$new/Contents/Resources/"
plist="$new/Contents/Info.plist"
put() { /usr/libexec/PlistBuddy -c "Add :$1 $2 $3" "$plist" >/dev/null; }
put CFBundleIdentifier string com.glassboxlab.terminal-deck
put CFBundleName string "Terminal Deck"
put CFBundleExecutable string TerminalDeck
put CFBundlePackageType string APPL
put CFBundleIconFile string icon
put CFBundleShortVersionString string "$version"
put LSMinimumSystemVersion string 12.0
put NSHighResolutionCapable bool true
put NSAppleEventsUsageDescription string "Terminal Deck shows your terminal windows and moves the one you pick."
put NSAppTransportSecurity dict ""
put NSAppTransportSecurity:NSAllowsLocalNetworking bool true
codesign --force --sign - "$new" 2>/dev/null
mkdir -p "$(dirname "$dest")"
if [ -d "$dest" ]; then rm -rf "$dest"; fi
mv "$new" "$dest"
echo "Built $dest"
