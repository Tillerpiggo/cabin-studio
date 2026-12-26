#!/bin/bash
# ./build.sh            The finished app: optimized as a whole and without the checks.
# ./build.sh --quick    For everyday work. It compiles only what changed, adds the
#                       checks and leaves the finished app alone: build/Quick.
# ./build.sh --checked  The finished app's settings with the checks in it, to measure
#                       speed: build/Checked.
set -eu
cd "$(dirname "$0")"
if [[ $(uname -m) != arm64 ]]; then echo "Cabin Studio needs a Mac with Apple silicon." >&2; exit 1; fi
if ! xcrun --find swiftc >/dev/null 2>&1; then echo "Install Apple's command line tools first: xcode-select --install" >&2; exit 1; fi
export MACOSX_DEPLOYMENT_TARGET=14.0
export CLANG_MODULE_CACHE_PATH="$PWD/build/Modules"
cores=$(sysctl -n hw.ncpu)
out=build
sources=(Sources/*.swift)
flags=(-O -whole-module-optimization -num-threads "$cores")
case ${1:-} in
  "") ;;
  --quick) out=build/Quick; sources+=(Tests/*.swift); flags=(-O -D CHECKS -incremental -enable-batch-mode -j "$cores" -output-file-map build/Quick/objects/map.json) ;;
  --checked) out=build/Checked; sources+=(Tests/*.swift); flags+=(-D CHECKS) ;;
  *) sed -n '2,6s/^# //p' "$0"; exit 2 ;;
esac
app="$out/Cabin Studio 2.17.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
parts=(Mixer Tempo Spectrum Lighten Shards Brush NoteFile)
for name in "${parts[@]}"; do
  if [[ ! -f build/$name.o || Sources/$name.cpp -nt build/$name.o || Sources/Bridge.h -nt build/$name.o ]]; then
    clang++ -O3 -std=c++17 -c Sources/$name.cpp -o build/$name.o &
  fi
done
wait
objects=("${parts[@]/%/.o}")
if [[ $out == build/Quick ]]; then
  # The compiler keeps one object file for each source here and reuses them.
  mkdir -p $out/objects
  {
    printf '{"": {"swift-dependencies": "%s/objects/all.swiftdeps"}' $out
    for file in "${sources[@]}"; do
      name=$out/objects/$(basename "$file" .swift)
      printf ',\n"%s": {"object": "%s.o", "swift-dependencies": "%s.swiftdeps"}' "$file" "$name" "$name"
    done
    echo '}'
  } > $out/objects/map.json
fi
cp -RX Resources/* "$app/Contents/Resources/"
cp -X Info.plist "$app/Contents/"
swiftc -swift-version 5 -module-name CabinStudio -target "arm64-apple-macosx$MACOSX_DEPLOYMENT_TARGET" "${flags[@]}" -import-objc-header Sources/Bridge.h "${sources[@]}" "${objects[@]/#/build/}" -lc++ -o "$app/Contents/MacOS/CabinStudio"
xattr -cr "$app"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
