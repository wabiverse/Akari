#!/usr/bin/env bash
#
# notarize-app.sh
#
# notarizes and staples a signed app, then zips it for download
#
# usage: Tools/Distribute/notarize-app.sh <app> <zip> [notary profile]
#
# one time setup, with an app specific password from account.apple.com:
#   xcrun notarytool store-credentials kraken-notary --apple-id <apple id> --team-id <team id>

set -euo pipefail

usage="usage: notarize-app.sh <app> <zip> [notary profile]"
app="${1:?$usage}"
zip="${2:?$usage}"
profile="${3:-kraken-notary}"

fail() { echo "error: $*" >&2; exit 1; }

codesign --verify --deep --strict "$app" || fail "$app is not signed"

signature="$(codesign -dvv "$app" 2>&1)"
[[ "$signature" == *"Authority=Developer ID Application"* ]] || fail "$app is not signed with a Developer ID Application certificate"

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

xcrun stapler staple "$app"
spctl --assess --type execute --verbose=2 "$app"

# the download holds the stapled app, so it opens without a connection too
mkdir -p "$(dirname "$zip")"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
shasum -a 256 "$zip"
