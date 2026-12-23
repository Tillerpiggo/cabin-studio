#!/bin/bash
# Makes build/release/Cabin-Studio-<version>.zip, signed and notarized by Apple.
# It builds the last commit, not the working folder, so files that Git ignores
# (such as the private song) can never end up in a public download.
#
# Needs a Developer ID Application certificate and, once per Mac:
#   xcrun notarytool store-credentials cabin-notary
# Pass --sign-only to stop before notarization.
set -euo pipefail
cd "$(dirname "$0")"
profile=${NOTARY_PROFILE:-cabin-notary}
identity=${SIGN_IDENTITY:-Developer ID Application}
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
out="$PWD/build/release"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"
git archive HEAD | tar -x -C "$work"
"$work/build.sh"
app="$work/build/Cabin Studio $version.app"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
if find "$app" -name '*.mp3' | grep -q .; then echo "The app contains an MP3. Stopping." >&2; exit 1; fi
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --strict --verbose=2 "$app"
zip="$out/Cabin-Studio-$version.zip"
if [[ ${1:-} == --sign-only ]]; then
  ditto -c -k --keepParent "$app" "${zip%.zip}-not-notarized.zip"
  echo "Signed but not notarized: ${zip%.zip}-not-notarized.zip"
  exit 0
fi
ditto -c -k --keepParent "$app" "$work/upload.zip"
xcrun notarytool submit "$work/upload.zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
spctl --assess --type execute --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$zip"
echo "Ready to publish: $zip"
