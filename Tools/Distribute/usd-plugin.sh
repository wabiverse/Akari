#!/usr/bin/env bash
#
# usd-plugin.sh
#
# packages libAkari as a hydra plugin folder for a vanilla openusd of the version swift-usd builds
#
# usage: Tools/Distribute/usd-plugin.sh <products dir> <out dir> [openusd root] [identity]
#
# openusd and tbb come from the host and everything else akari needs is copied into the folder
# the openusd root is only read to check it has every library and function akari needs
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
mkdir -p "$out"

# the host library a dependency stands for, empty when akari brings its own copy
# the source build links dylibs named like openusd's own and apple/SwiftUsd links frameworks
hostLibrary() {
  local name="$1"
  case "$name" in
    libusd_*.dylib|libtbb.12.dylib) echo "$name" ;;
    Usd_*) echo "libusd_$(echo "${name:4:1}" | tr '[:upper:]' '[:lower:]')${name:5}.dylib" ;;
    TBB) echo "libtbb.dylib" ;;
    OsdCPU) echo "libosdCPU.3.6.1.dylib" ;;
    OsdGPU) echo "libosdGPU.3.6.1.dylib" ;;
  esac
}

# the plugins openusd ships, a host loads its own
isUsdPlugin() {
  case "$1" in
    hdStorm|hdEmbree|hioAvif|hioImageIO|hioOpenEXR|sdrGlslfx|usdAbc|usdShaders) return 0 ;;
    libhdStorm.dylib|libhdEmbree.dylib|libhio*.dylib|libsdrGlslfx.dylib|libusd[A-Z]*.dylib) return 0 ;;
    *) return 1 ;;
  esac
}

queue=("$out/libAkari.dylib")
cp "$products/libAkari.dylib" "$out/"
buildArgs=""

# walks every binary in the folder, pointing it at what the host provides and copying in what it does not
while ((${#queue[@]})); do
  binary="${queue[0]}"
  queue=("${queue[@]:1}")
  chmod u+w "$binary"

  while read -r dep; do
    case "$dep" in
      @rpath/*.framework/*)
        name="${dep#@rpath/}"
        name="${name%%.framework/*}"
        ;;
      @rpath/libswift*) continue ;;
      @rpath/*.dylib) name="${dep#@rpath/}" ;;
      *) continue ;;
    esac
    isUsdPlugin "$name" && fail "$(basename "$binary") links the openusd plugin $name, build with -dead_strip_dylibs"
    [[ "$name" == TBB ]] && buildArgs="--no-onetbb "

    host="$(hostLibrary "$name")"
    if [[ -n "$host" ]]; then
      [[ -z "$usdRoot" || -e "$usdRoot/lib/$host" ]] || fail "$name has no $host in $usdRoot/lib, is it the same openusd version"
      [[ "$dep" == "@rpath/$host" ]] || install_name_tool -change "$dep" "@rpath/$host" "$binary"
    elif [[ "$dep" == *.framework/* ]]; then
      [[ -e "$out/Frameworks/$name.framework" ]] && continue
      [[ -d "$products/$name.framework" ]] || fail "$(basename "$binary") needs $name.framework, missing from $products"
      mkdir -p "$out/Frameworks"
      cp -R "$products/$name.framework" "$out/Frameworks/"
      queue+=("$(cd "$out/Frameworks/$name.framework" && pwd -P)/$(readlink "$name" 2>/dev/null || echo "$name")")
    elif [[ ! -e "$out/$name" ]]; then
      [[ -f "$products/$name" ]] || fail "$(basename "$binary") needs $name, missing from $products"
      cp "$products/$name" "$out/"
      queue+=("$out/$name")
    fi
  done < <(otool -L "$binary" | tail -n +2 | awk '{print $1}')
done

# a function the openusd install does not have keeps the plugin from loading there, unless it is linked weakly
if [[ -n "$usdRoot" ]]; then
  missing="$(comm -23 \
    <(nm -m "$out/libAkari.dylib" | sed -n 's/.*(undefined) external \([^ ]*\) (from libusd_.*/\1/p' | sort -u) \
    <(nm -gUj "$usdRoot"/lib/libusd_*.dylib 2>/dev/null | sort -u) | c++filt)"
  [[ -z "$missing" ]] || fail "$usdRoot does not have these functions, see vanillaOpenUSD.cpp"$'\n'"$missing"
fi

# libraries come from the folder first and then from the host's openusd, libAkari's rpaths cover all of them
for rpath in @loader_path @loader_path/Frameworks; do
  [[ "$rpath" == */Frameworks && ! -d "$out/Frameworks" ]] && continue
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
  OpenUSD ${usdVersion:-26.11} (v${usdVersion:-26.11}.1 is what it is built against), as shared libraries with
  imaging, validation and exec left on, which is how build_usd.py builds it:

     git checkout v${usdVersion:-26.11}.1
     python3 build_scripts/build_usd.py ${buildArgs}/path/to/install

  Hydra running on Metal, the default on macOS

Install
  1. unzip this folder anywhere, keep everything in it together
  2. point OpenUSD at it, then pick Akari as the renderer:

     export PXR_PLUGINPATH_NAME="/path/to/Akari:\$PXR_PLUGINPATH_NAME"
     usdview scene.usda --renderer Akari

Akari uses the OpenUSD it is loaded into, it brings no copy of its own.
EOF

# changing rpaths broke the signatures, so everything is signed again
identity="$(security find-identity -v -p codesigning | grep "$search" | head -1 | awk '{print $2}' || true)"
if [[ -n "$identity" ]]; then
  sign=(codesign -f -s "$identity" --timestamp --options runtime)
  echo "signing with $(security find-identity -v -p codesigning | grep "$identity" | sed 's/.*"\(.*\)"/\1/')"
else
  sign=(codesign -f -s -)
  echo "warning: no '$search' certificate in the keychain, signing ad hoc, the plugin only loads on this mac" >&2
fi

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
