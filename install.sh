#!/bin/zsh
# Glass Chat installer. Builds the app on this Mac and puts it in ~/Applications. macOS only.
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/Glass Chat.app"

# --- Checks -----------------------------------------------------------------
if [[ "$(uname)" != "Darwin" ]]; then
  echo "Sorry, Glass Chat only works on a Mac."
  exit 1
fi
major=$(sw_vers -productVersion | cut -d. -f1)
if (( major < 13 )); then
  echo "Glass Chat needs macOS 13 (Ventura) or newer. This Mac has macOS $(sw_vers -productVersion)."
  exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Glass Chat is built on your Mac, which needs Apple's free Command Line Tools."
  echo "A window will pop up: click Install, wait until it finishes, then run ./install.sh again."
  xcode-select --install 2>/dev/null || true
  exit 1
fi

# --- Build ------------------------------------------------------------------
echo "Building Glass Chat (takes about a minute)..."
# Build first, replace the old app only once that worked: a failed build leaves the old version in place.
BIN="$(mktemp -d)/GlassChat"
swiftc -O -swift-version 5 main.swift CopyUnlock.swift FindBox.swift AnswerBox.swift -o "$BIN" 2> build-errors.log || {
  echo "Build failed. Details are in build-errors.log"; exit 1; }
rm -f build-errors.log
# -a: also when Glass Chat itself runs this (Check for Updates); without it pkill skips the app that started it.
pkill -a -x GlassChat 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mv "$BIN" "$APP/Contents/MacOS/GlassChat"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.glasschat</string>
  <key>CFBundleName</key><string>Glass Chat</string>
  <key>CFBundleExecutable</key><string>GlassChat</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Glass Chat runs a small script in Safari's current tab so you can copy text and find words.</string>
</dict></plist>
EOF
plutil -insert GlassChatSource -string "$PWD" "$APP/Contents/Info.plist" # where "Check for Updates" finds this folder
codesign -s - --force "$APP" >/dev/null 2>&1
echo "Installed: $APP"

# --- Open at login (asks first) ---------------------------------------------
# GLASSCHAT_UPDATE is set by the app's own "Check for Updates": no questions then.
if [[ -z "$GLASSCHAT_UPDATE" ]] && ! osascript -e 'tell application "System Events" to get the name of every login item' 2>/dev/null | grep -q "Glass Chat"; then
  read "ans?Open Glass Chat automatically when you log in? [Y/n] "
  if [[ "$ans" != [nN]* ]]; then
    osascript -e "tell application \"System Events\" to make login item at end with properties {path:\"$APP\", hidden:false}" >/dev/null \
      && echo "Glass Chat will open when you log in."
  fi
fi

open "$APP"
echo "Done! Press Option+A to show or hide Glass Chat."
