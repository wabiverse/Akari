#!/usr/bin/env bash
#
# usd-plugin.sh
#
# packages libAkari as a hydra plugin folder for a vanilla openusd of the version apple/SwiftUsd ships
#
# usage: Tools/Distribute/usd-plugin.sh <products dir> <out dir> [openusd root] [identity]
#
# openusd, tbb and opensubdiv come from the host and everything else akari needs is copied into the folder
# the openusd root is only read for its library names
# without a Developer ID Application certificate the plugin is signed ad hoc and only loads on this mac

set -euo pipefail

products="${1:?usage: usd-plugin.sh <products dir> <out dir> [openusd root] [identity]}"
out="${2:?usage: usd-plugin.sh <products dir> <out dir> [openusd root] [identity]}"
usdRoot="${3:-}"
search="${4:-Developer ID Application}"

fail() { echo "error: $*" >&2; exit 1; }

[[ -f "$products/libAkari.dylib" ]] || fail "no libAkari.dylib in $products, run make plugin"
[[ -z "$usdRoot" || -d "$usdRoot/lib" ]] || fail "$usdRoot has no lib folder, pass the root of an openusd install"

here="$(cd "$(dirname "$0")/../.." && pwd)"

rm -rf "$out"
mkdir -p "$out/Frameworks"

# the host library a framework stands for, empty when akari brings its own copy
hostLibrary() {
  local name="$1" lib
  case "$name" in
    Usd_*) lib="libusd_$(echo "${name:4:1}" | tr '[:upper:]' '[:lower:]')${name:5}.dylib" ;;
    TBB) lib="libtbb.dylib" ;;
    OsdCPU) lib="libosdCPU.3.6.1.dylib" ;;
    OsdGPU) lib="libosdGPU.3.6.1.dylib" ;;
    *) return 0 ;;
  esac

  if [[ -n "$usdRoot" ]]; then
    [[ -e "$usdRoot/lib/$lib" ]] || fail "$name has no $lib in $usdRoot/lib, is it the same openusd version"
    otool -D "$usdRoot/lib/$lib" | tail -1
  else
    echo "@rpath/$lib"
  fi
}

# the openusd plugins apple builds as frameworks, a host loads its own
isUsdPlugin() {
  case "$1" in
    hdStorm|hdEmbree|hioAvif|hioImageIO|hioOpenEXR|sdrGlslfx|usdAbc|usdShaders) return 0 ;;
    *) return 1 ;;
  esac
}

queue=("$out/libAkari.dylib")
cp "$products/libAkari.dylib" "$out/"

# walks every binary in the folder, renaming what the host provides and copying in what it does not
while ((${#queue[@]})); do
  binary="${queue[0]}"
  queue=("${queue[@]:1}")
  chmod u+w "$binary"

  while read -r dep; do
    case "$dep" in
      @rpath/*.framework/*)
        name="${dep#@rpath/}"
        name="${name%%.framework/*}"
        isUsdPlugin "$name" && fail "$(basename "$binary") links the openusd plugin $name, build with -dead_strip_dylibs"

        host="$(hostLibrary "$name")"
        if [[ -n "$host" ]]; then
          install_name_tool -change "$dep" "$host" "$binary"
        elif [[ ! -e "$out/Frameworks/$name.framework" ]]; then
          [[ -d "$products/$name.framework" ]] || fail "$(basename "$binary") needs $name.framework, missing from $products"
          cp -R "$products/$name.framework" "$out/Frameworks/"
          queue+=("$(cd "$out/Frameworks/$name.framework" && pwd -P)/$(readlink "$name" 2>/dev/null || echo "$name")")
        fi
        ;;
      @rpath/lib*.dylib)
        lib="${dep#@rpath/}"
        if [[ ! -e "$out/$lib" ]]; then
          [[ -f "$products/$lib" ]] || fail "$(basename "$binary") needs $lib, missing from $products"
          cp "$products/$lib" "$out/"
          queue+=("$out/$lib")
        fi
        ;;
    esac
  done < <(otool -L "$binary" | tail -n +2 | awk '{print $1}')
done

# libraries come from the folder first and then from the host's openusd, libAkari's rpaths cover all of them
for rpath in @loader_path @loader_path/Frameworks; do
  otool -l "$out/libAkari.dylib" | grep -q "path $rpath " || install_name_tool -add_rpath "$rpath" "$out/libAkari.dylib"
done

# the resource bundles akari looks for beside its own binary
for bundle in Akari_AkariRender Akari_HdAkari SwiftLabGL_LabGL; do
  [[ -d "$products/$bundle.bundle" ]] && cp -R "$products/$bundle.bundle" "$out/"
done

# the renderer plugin, loaded from libAkari instead of the app binary
sed 's|"LibraryPath": ""|"LibraryPath": "libAkari.dylib"|' "$here/Sources/HdAkari/Resources/plugInfo.json" > "$out/plugInfo.json"
grep -q '"LibraryPath": "libAkari.dylib"' "$out/plugInfo.json" || fail "could not point plugInfo.json at libAkari.dylib"

# the readme for someone who downloads the plugin
usdVersion="$(sed -n 's/.*pxrInternal_v0_\([0-9]*\)_\([0-9]*\)__pxrReserved__.*/\1.\2/p' <(nm -gU "$out/libAkari.dylib" | c++filt | head -2000) | head -1)"
cat > "$out/INSTALL.txt" <<EOF
Akari, a Hydra render delegate for OpenUSD

Requirements
  macOS on Apple silicon, macOS 15 or later
  OpenUSD ${usdVersion:-26.11} (v${usdVersion:-26.11}.1 is what it is built against), built with TBB 2020 as
  apple/SwiftUsd is, as shared libraries with imaging, validation and exec left on:

     git checkout v${usdVersion:-26.11}.1
     python3 build_scripts/build_usd.py --no-onetbb /path/to/install

  Hydra running on Metal, the default on macOS

Install
  1. unzip this folder anywhere, keep everything in it together
  2. point OpenUSD at it, then pick Akari as the renderer:

     export PXR_PLUGINPATH_NAME="/path/to/Akari:\$PXR_PLUGINPATH_NAME"
     usdview scene.usda --renderer Akari

Akari uses the OpenUSD it is loaded into, it brings no copy of its own.
EOF

# renaming broke the signatures, so everything is signed again
identity="$(security find-identity -v -p codesigning | grep "$search" | head -1 | awk '{print $2}' || true)"
if [[ -n "$identity" ]]; then
  sign=(codesign -f -s "$identity" --timestamp --options runtime)
  echo "signing with $(security find-identity -v -p codesigning | grep "$identity" | sed 's/.*"\(.*\)"/\1/')"
else
  sign=(codesign -f -s -)
  echo "warning: no '$search' certificate in the keychain, signing ad hoc, the plugin only loads on this mac" >&2
fi

# the frameworks arrive read only from the package checkout
chmod -R u+w "$out"

# a framework is signed as a bundle, after anything nested in it
for framework in "$out"/Frameworks/*.framework; do
  [[ -e "$framework" ]] && "${sign[@]}" "$framework"
done
for binary in "$out"/*.dylib; do
  "${sign[@]}" "$binary"
done

echo "packaged the akari hydra plugin into $out"
echo "use it with: PXR_PLUGINPATH_NAME=\"$(cd "$out" && pwd)\" usdview scene.usda --renderer Akari"
