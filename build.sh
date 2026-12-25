#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ $(uname -m) != arm64 ]]; then echo "Cabin Studio needs a Mac with Apple silicon." >&2; exit 1; fi
if ! xcrun --find swiftc >/dev/null 2>&1; then echo "Install Apple's command line tools first: xcode-select --install" >&2; exit 1; fi
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$PWD/build/Modules"
app="build/Cabin Studio 2.17.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
parts=(Mixer Tempo Spectrum Lighten Shards Brush NoteFile)
for name in "${parts[@]}"; do
  if [[ ! -f build/$name.o || Sources/$name.cpp -nt build/$name.o || Sources/Bridge.h -nt build/$name.o ]]; then
    clang++ -O3 -std=c++17 -c Sources/$name.cpp -o build/$name.o
  fi
done
objects=("${parts[@]/%/.o}")
cp -RX Resources/* "$app/Contents/Resources/"
cp -X Info.plist "$app/Contents/"
swiftc -swift-version 5 -target "arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" ${FLAGS:--O -whole-module-optimization} -import-objc-header Sources/Bridge.h Sources/*.swift "${objects[@]/#/build/}" -lc++ -o "$app/Contents/MacOS/CabinStudio"
xattr -cr "$app"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
