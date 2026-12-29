#!/usr/bin/env bash
#
# ship-all.sh
#
# ships everything to github and testflight
#
# usage: Tools/Distribute/ship-all.sh 0.1.0
#
# IOS_PROFILE names the App Store provisioning profile when it is somewhere else than in Downloads

set -euo pipefail

# move to the root directory of the git repo where this script lives.
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(git -C "$script_dir" rev-parse --show-toplevel)"
cd "$repo_root"

# require a version argument (strips a leading 'v' if you type v0.1.0).
raw_version="${1:?Usage: $0 <version> (e.g., 0.1.0)}"
release_version="${raw_version#v}"
tag="v${release_version}"
repo="wabiverse/Akari"

echo "🚀 Shipping version v${release_version} to ${repo}..."

echo "🏷️  Force updating annotated tag ${tag} to current commit ($(git rev-parse --short HEAD))..."
git tag -f -a "$tag" -m "$tag"
git push -f origin "$tag"

# 1. build and upload dmg.
make dmg
GODEBUG=http2client=0 gh release upload "v${release_version}" ".build/dist/Kraken-${release_version}.dmg" --repo "$repo" --clobber

# 2. build, notarize, and upload hydra plugin.
make plugin
Tools/Distribute/notarize-app.sh ".build/plugin/Akari" ".build/dist/Akari-HydraPlugin-macOS-arm64.zip"
GODEBUG=http2client=0 gh release upload "v${release_version}" ".build/dist/Akari-HydraPlugin-macOS-arm64.zip" --repo "$repo" --clobber

# 3. build, notarize, and upload usdview.
make usdview NOTARIZE=1
Tools/Distribute/notarize-app.sh ".build/bundler/apps/usdview/usdview.app" ".build/dist/usdview-macOS-arm64.zip"
GODEBUG=http2client=0 gh release upload "v${release_version}" ".build/dist/usdview-macOS-arm64.zip" --repo "$repo" --clobber

# 4. build, provision, and upload iOS app to testflight.
make testflight IOS_PROFILE="${IOS_PROFILE:-$HOME/Downloads/foundationwabiusdprovisioning.mobileprovision}"

echo "✅ Successfully shipped v${release_version}!"
