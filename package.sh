#!/bin/zsh
# Makes the zip for a GitHub release. Run ./build.sh first.
# The copy is signed without a name, so nobody's Apple ID email ends up inside a public file.
set -euo pipefail
cd "${0:A:h}"
WORK="$(mktemp -d)"
ditto iMutter.app "$WORK/iMutter.app"
NOTES="$WORK/iMutter.app/Contents/Resources/Licenses"
mkdir -p "$NOTES"
cp LICENSE "$NOTES/iMutter.txt"
cp "$(brew --prefix llama.cpp)/LICENSE" "$NOTES/llama.cpp.txt"
for tool in openssl@4 openssl@3 libomp ggml; do
  for file in "$(brew --prefix)/opt/$tool"/LICENSE*(N); do cp "$file" "$NOTES/$tool.txt"; done
done
cp .build/checkouts/FluidAudio/LICENSE "$NOTES/FluidAudio.txt"
for file in "$WORK"/iMutter.app/Contents/Resources/llama/*; do codesign --force --sign - "$file" 2>/dev/null; done
codesign --force --sign - "$WORK/iMutter.app"
codesign --verify --deep --strict "$WORK/iMutter.app"
ditto -c -k --keepParent "$WORK/iMutter.app" "$WORK/iMutter.zip"
mv -f "$WORK/iMutter.zip" iMutter.zip
ls "$NOTES"; ls -l iMutter.zip | awk '{ printf "iMutter.zip %.1f MB\n", $5 / 1048576 }'
