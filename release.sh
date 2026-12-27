#!/bin/zsh
# Makes a notarized iMutter.zip, signed on Oceanway (the signing Mac). Run ./build.sh first.
# Needs Oceanway's client in oceanway/, which stays out of git, OpenSSH 10.6 (brew install openssh), and an enrolled key.
# It asks for the key's passphrase, and forgets it when it's done. iMutter.app is never changed,
# and iMutter.zip is only replaced once everything below has passed.
set -euo pipefail
cd "${0:A:h}"
CLIENT="${OCEANWAY_CLIENT:-oceanway/oceanway-notarize}"
STAGE=".build/oceanway"
APP="$STAGE/iMutter.app"
KEY="$HOME/.ssh/oceanway-notary"
SSH="$(brew --prefix)/opt/openssh/bin"
fail() { echo "Stopped: $1" >&2; exit 1; }
[[ -d iMutter.app ]] || fail "there's no iMutter.app. Run ./build.sh first."
[[ -f "$CLIENT" ]] || fail "$CLIENT is missing. Put Oceanway's client there."
[[ -f "${CLIENT:h}/oceanway.hosts" ]] || fail "oceanway.hosts has to be next to $CLIENT."
[[ -x "$SSH/ssh-agent" ]] || fail "OpenSSH 10.6 is missing. Install it with: brew install openssh"
[[ -f "$KEY" && -f "$KEY.pub" ]] || fail "$KEY is missing. It has to be made and enrolled first."

# macOS's own ssh-agent can't hold this kind of key, so this one runs just for the release.
eval "$("$SSH/ssh-agent" -s)" > /dev/null
trap '"$SSH/ssh-agent" -k > /dev/null' EXIT
trap 'exit 130' INT TERM
"$SSH/ssh-add" -q -t 1h "$KEY" || fail "the key wasn't unlocked."

# A copy with no name in its signature. It shows the hardened runtime and permissions that Oceanway's signature should have.
rm -rf "$STAGE"
mkdir -p "$STAGE"
./package.sh "$STAGE/plain.zip"
ditto -x -k "$STAGE/plain.zip" "$STAGE"
rm "$STAGE/plain.zip"
codesign --force --options runtime --sign - "$APP"/Contents/Resources/llama/*.(dylib|so) 2>/dev/null
codesign --force --options runtime --entitlements signing/llama-server.entitlements --sign - "$APP/Contents/Resources/llama/llama-server" 2>/dev/null
codesign --force --options runtime --entitlements signing/iMutter.entitlements --sign - "$APP" 2>/dev/null

python3 "$CLIENT" "$APP"
ZIPS=("$STAGE"/*.zip(N))
(( ${#ZIPS} == 1 )) || fail "expected one zip back from Oceanway, but found ${#ZIPS}."

# Checks what came back.
BACK="$STAGE/back"
NEW="$BACK/iMutter.app"
ditto -x -k "${ZIPS[1]}" "$BACK"
[[ -d "$NEW" ]] || fail "the zip doesn't have iMutter.app at the top, so updates couldn't install it."
codesign --verify --deep --strict "$NEW" || fail "the signature is broken."
# Exactly the permissions in signing/, no more and no less.
rights() { plutil -convert json -r -o - "$1"; }
matches() { codesign -d --entitlements - --xml "$1" 2>/dev/null > "$STAGE/rights.plist"; [[ -s "$STAGE/rights.plist" && "$(rights "$STAGE/rights.plist")" == "$(rights "$2")" ]]; }
matches "$NEW" signing/iMutter.entitlements || fail "iMutter's permissions are wrong. Without the microphone one, it can't hear anything."
matches "$NEW/Contents/Resources/llama/llama-server" signing/llama-server.entitlements || fail "llama-server's permissions are wrong. Without its one, iMutter uses 2.3 GB more memory."
for file in Contents/MacOS/iMutter Contents/Resources/llama/llama-server; do [[ -x "$NEW/$file" ]] || fail "${file:t} came back without permission to run."; done
TEAM=""
for file in "$NEW"/Contents/MacOS/iMutter "$NEW"/Contents/Resources/llama/*; do
  info="$(codesign -dvv "$file" 2>&1)"
  [[ "$info" == *"(runtime)"* ]] || fail "${file:t} doesn't have the hardened runtime."
  [[ "$info" == *"Authority=Developer ID Application:"* ]] || fail "${file:t} isn't signed with a Developer ID."
  [[ "$info" == *"Timestamp="* ]] || fail "${file:t} has no secure timestamp."
  team="$(awk -F= '/^TeamIdentifier/ {print $2}' <<< "$info")"
  [[ "${TEAM:=$team}" == "$team" ]] || fail "${file:t} is signed by a different team."
done
# Only signatures may differ from what was sent.
for file in "$APP"/**/*(.D); do
  part="${file#$APP/}"
  [[ "$part" == */_CodeSignature/* || "$part" == Contents/MacOS/* || "$part" == Contents/Resources/llama/* ]] && continue
  cmp -s "$file" "$NEW/$part" || fail "$part changed on the way."
done
verdict="$(spctl --assess --type execute -vv "$NEW" 2>&1)" || fail "Gatekeeper says no: $verdict"
[[ "$verdict" == *"source=Notarized Developer ID"* ]] || fail "it isn't notarized: $verdict"
xcrun stapler validate -q "$NEW" || fail "the notarization ticket isn't attached, so a first launch without internet would fail."

cp "${ZIPS[1]}" iMutter.zip
echo "iMutter.zip is notarized (team $TEAM)."
