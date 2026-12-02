#!/bin/sh
# Builds the download: a universal, signed and notarized Odo.app in a signed and
# notarized DMG, "build/Odo-<version>.dmg".
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
#
# Needs, once per Mac:
#   - a "Developer ID Application" certificate in the keychain
#     (check: security find-identity -v -p codesigning)
#   - notary credentials saved as a keychain profile:
#     xcrun notarytool store-credentials "odo-notary" --apple-id <id> --team-id <team>
# ODO_SIGN_IDENTITY picks a certificate if there are several; ODO_NOTARY_PROFILE
# names another profile than "odo-notary".
set -e
cd "$(dirname "$0")/.."

profile="${ODO_NOTARY_PROFILE:-odo-notary}"
identity="${ODO_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
  | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
if [ -z "$identity" ]; then
  echo "No \"Developer ID Application\" certificate in the keychain." >&2
  echo "For a local build without one, use ./scripts/bundle.sh." >&2
  exit 1
fi
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || {
  echo "Notary profile \"$profile\" is missing or invalid; see the top of $0." >&2
  exit 1
}
echo "Signing as: $identity"

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
dmg="build/Odo-$version.dmg"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Submits a file to Apple and waits; on rejection prints Apple's log and stops.
notarize() {
  out=$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait 2>&1) || true
  echo "$out"
  echo "$out" | grep -q "status: Accepted" && return 0
  id=$(echo "$out" | sed -n 's/^ *id: //p' | head -1)
  [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$profile"
  echo "Notarization of $1 failed." >&2
  exit 1
}

./scripts/bundle.sh --universal

# 1. The app: hardened runtime and a secure timestamp, both required by Apple.
#    Notarized and stapled on its own, because Homebrew copies the app out of
#    the DMG; the stapled ticket lets it open even without a network.
codesign --force --options runtime --timestamp --sign "$identity" build/Odo.app
codesign --verify --strict --verbose=2 build/Odo.app
ditto -c -k --keepParent build/Odo.app "$tmp/Odo.zip"
notarize "$tmp/Odo.zip"
xcrun stapler staple build/Odo.app

# 2. The DMG around it: signed, notarized and stapled as well.
./scripts/make-dmg.sh "$dmg"
rm -rf build/Odo.app
codesign --force --timestamp --sign "$identity" "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"

sha=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
echo
echo "Done: $dmg (signed and notarized)"
echo "Next:"
echo "  gh release create v$version $dmg --title \"Odo $version\""
echo "  then in kuehlpaul/homebrew-tap, Casks/odo.rb:"
echo "    version \"$version\""
echo "    sha256 \"$sha\""
