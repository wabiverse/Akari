#!/usr/bin/env bash
#
# notarize-app.sh
#
# notarizes and staples a signed app, then zips it for download
# a plugin folder works too, it has nowhere to staple a ticket so macOS looks that up online
#
# usage: Tools/Distribute/notarize-app.sh <app or folder> <zip> [notary profile]
#
# one time setup, with an app specific password from account.apple.com:
#   xcrun notarytool store-credentials kraken-notary --apple-id <apple id> --team-id <team id>

set -euo pipefail

usage="usage: notarize-app.sh <app or folder> <zip> [notary profile]"
app="${1:?$usage}"
zip="${2:?$usage}"
profile="${3:-kraken-notary}"

fail() { echo "error: $*" >&2; exit 1; }

signed=("$app")
[[ "$app" == *.app ]] || signed=("$app"/*.dylib)

for item in "${signed[@]}"; do
  codesign --verify --deep --strict "$item" || fail "$item is not signed"

  signature="$(codesign -dvv "$item" 2>&1)"
  [[ "$signature" == *"Authority=Developer ID Application"* ]] || fail "$item is not signed with a Developer ID Application certificate"
done

xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
  || fail "no notarytool credentials named '$profile', see the setup step at the top of this script"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "notarizing $(basename "$app")"
upload="$work/$(basename "$app" .app).zip"
ditto -c -k --keepParent "$app" "$upload"

# notarytool now and then crashes while it uploads on macOS 27, the same upload goes through when tried again
tries=0
until result="$(xcrun notarytool submit "$upload" --keychain-profile "$profile" --no-progress --wait --output-format json)"; do
  tries=$((tries + 1))
  [[ $tries -lt 3 ]] || fail "notarytool kept failing"
  echo "notarytool failed, trying again"
done

status="$(plutil -extract status raw -o - - <<< "$result")"
if [[ "$status" != "Accepted" ]]; then
  xcrun notarytool log "$(plutil -extract id raw -o - - <<< "$result")" --keychain-profile "$profile" >&2 || true
  fail "notarization came back $status"
fi

if [[ "$app" == *.app ]]; then
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose=2 "$app"
fi

# the download holds the stapled app, so it opens without a connection too
# extended attributes stay out, unzip in a terminal writes each one as a file and that breaks the signature
mkdir -p "$(dirname "$zip")"
rm -f "$zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip"
shasum -a 256 "$zip"
