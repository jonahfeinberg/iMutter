#!/bin/zsh
# Builds iMutter.app in this folder. Needs Xcode 27 or newer, and llama.cpp from Homebrew (its files are copied into the app).
set -euo pipefail
cd "${0:A:h}"
APP="iMutter.app"
RUNNER="${LLAMA_SERVER:-$(command -v llama-server || true)}"
[[ -n "$RUNNER" ]] || { echo "llama-server is missing. Install it with: brew install llama.cpp"; exit 1; }

swift build -c release
BIN="$(swift build -c release --show-bin-path)/iMutter"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/llama"
cp "$BIN" "$APP/Contents/MacOS/iMutter"
cp site/public/fonts/funnel-display.woff2 "$APP/Contents/Resources/"
cp site/public/fonts/OFL.txt "$APP/Contents/Resources/funnel-display-license.txt"
cp runner/qjs.sh "$APP/Contents/Resources/qjs.sh"
chmod 755 "$APP/Contents/Resources/qjs.sh"
mkdir -p "$APP/Contents/Resources/sounds"
swiftc -O sounds/make-sounds.swift -o .build/make-sounds
.build/make-sounds "$APP/Contents/Resources/sounds" --app > /dev/null
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.jonahfeinberg.imutter</string>
  <key>CFBundleName</key><string>iMutter</string>
  <key>CFBundleDisplayName</key><string>iMutter</string>
  <key>CFBundleExecutable</key><string>iMutter</string>
  <key>CFBundleIconFile</key><string>iMutter</string>
  <key>CFBundleIconName</key><string>iMutter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.5</string>
  <key>CFBundleVersion</key><string>7</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>iMutter listens while you hold the keys and turns your speech into text on this Mac.</string>
  <key>NSRemindersFullAccessUsageDescription</key><string>iMutter adds a reminder when you say “remind me”.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>iMutter</string>
    <key>CFBundleURLSchemes</key><array><string>imutter</string></array>
  </dict></array>
</dict></plist>
PLIST

# The app icon.
xcrun actool logo/iMutter.icon --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 27.0 --app-icon iMutter --output-partial-info-plist .build/icon.plist --output-format human-readable-text > .build/icon.log || { cat .build/icon.log; exit 1; }

# Copies the model runner and every library it needs, and points them at each other.
LLAMA="$APP/Contents/Resources/llama"
typeset -A SEEN
collect() {
  local file="$1" real="${1:A}" name="${1:t}" dep found
  [[ -n "${SEEN[$name]:-}" ]] && return
  SEEN[$name]=1
  cp "$real" "$LLAMA/$name"
  chmod u+w "$LLAMA/$name"
  for dep in $(otool -L "$real" | awk 'NR>1 {print $1}'); do
    case "$dep" in
      /usr/lib/*|/System/*) continue ;;
      @rpath/*|@loader_path/*) found="${real:h}/${dep:t}"; [[ -e "$found" ]] || found="${real:h:h}/lib/${dep:t}" ;;
      *) found="$dep" ;;
    esac
    [[ -e "$found" ]] || { echo "Can't find ${dep}"; exit 1; }
    collect "$found"
    install_name_tool -change "$dep" "@loader_path/${dep:t}" "$LLAMA/$name" 2>/dev/null
  done
  [[ "$name" == *.dylib ]] && install_name_tool -id "@loader_path/$name" "$LLAMA/$name" 2>/dev/null || true
}
collect "$RUNNER"
# ggml loads its Metal and CPU parts as plugins from beside the program.
GGML="$(otool -L "${RUNNER:A}" | awk '/libggml-base/ {print $1; exit}')"
for part in "${GGML:A:h:h}"/libexec/*.so(N) "${GGML:A:h:h}"/lib/ggml/*.so(N); do collect "$part"; done
clang -dynamiclib -O2 -mmacosx-version-min=27.0 -install_name @loader_path/lazy.dylib -o "$LLAMA/lazy.dylib" runner/lazy.c

# Set SIGN_AS to choose a certificate. A stable one lets macOS remember permissions between builds.
IDENTITY="${SIGN_AS:-$(security find-identity -v -p codesigning | awk '/[0-9]+\)/ {print $2; exit}')}"
xattr -cr "$APP"
for file in "$LLAMA"/*; do codesign --force --sign "${IDENTITY:--}" "$file" 2>/dev/null; done
codesign --force --sign "${IDENTITY:--}" "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP ($(du -sh "$APP" | cut -f1 | tr -d ' '))"
