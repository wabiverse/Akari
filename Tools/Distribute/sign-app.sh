#!/usr/bin/env bash
#
# sign-app.sh
#
# signs a bundled mac app with a Developer ID Application certificate and the hardened runtime, ready to notarize
#
# usage: Tools/Distribute/sign-app.sh <app> [identity] [bundle id]
#
# without a Developer ID Application certificate the app is signed ad hoc and only opens on this mac
# a bundle id replaces the one from Bundler.toml, for anyone who ships the app under their own name

set -euo pipefail

app="${1:?usage: sign-app.sh <app> [identity] [bundle id]}"
search="${2:-Developer ID Application}"
bundleID="${3:-}"

fail() { echo "error: $*" >&2; exit 1; }

[[ -d "$app/Contents" ]] || fail "$app is not a macOS app bundle"

name="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$app/Contents/Info.plist")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

[[ -z "$bundleID" ]] || /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundleID" "$app/Contents/Info.plist"

# usd loads render delegate plugins signed by other teams, such as hdPrman from a RenderMan install
cat > "$work/entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.cs.disable-library-validation</key>
  <true/>
</dict>
</plist>
PLIST

# the certificate by its hash, so a second matching name never picks the wrong one
identity="$(security find-identity -v -p codesigning | grep "$search" | head -1 | awk '{print $2}' || true)"
if [[ -n "$identity" ]]; then
  sign=(codesign --force --timestamp --options runtime --sign "$identity")
  echo "signing $name with $(security find-identity -v -p codesigning | grep "$identity" | head -1 | sed 's/.*"\(.*\)"/\1/')"
else
  sign=(codesign --force --sign -)
  echo "warning: no '$search' certificate in the keychain, signing ad hoc, the app only opens on this mac" >&2
fi

run() { "$@" 2>"$work/sign.log" || { cat "$work/sign.log" >&2; fail "could not sign ${*: -1}"; }; }

# loose mach-o files first, then frameworks as whole bundles, deepest first, then the app itself
chmod -R u+w "$app"
loose=()
while IFS= read -r -d '' file; do
  [[ "$file" == "$app/Contents/MacOS/$name" ]] || loose+=("$file")
done < <(find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' -o -path '*/MacOS/*' \) -print0)
for ((i = 0; i < ${#loose[@]}; i += 40)); do
  run "${sign[@]}" "${loose[@]:i:40}"
done
while IFS= read -r -d '' framework; do
  run "${sign[@]}" "$framework"
done < <(find "$app/Contents" -depth -type d -name '*.framework' -print0)

run "${sign[@]}" --entitlements "$work/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
