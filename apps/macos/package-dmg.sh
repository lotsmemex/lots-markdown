#!/bin/sh
# Builds the app and packs it into build/LotsMarkdown-<version>.dmg (app + Applications link).
# Defaults to ad-hoc signing without notarization for open-source local builds.
# Set LM_SIGN_IDENTITY (and optionally LM_NOTARY_PROFILE) or pass flags for Developer ID
# signing, Hardened Runtime, notarization, and ticket stapling.
# Usage: ./package-dmg.sh [--sign-identity ID] [--notary-profile PROFILE] [--no-build] [--out PATH]
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

sign_identity="${LM_SIGN_IDENTITY:-}"
notary_profile="${LM_NOTARY_PROFILE:-}"
skip_build=0
out_dmg=""

while [ $# -gt 0 ]; do
  case "$1" in
    --sign-identity)
      [ $# -ge 2 ] || { printf 'error: --sign-identity requires a value\n' >&2; exit 2; }
      sign_identity="$2"
      shift 2
      ;;
    --sign-identity=*)
      sign_identity="${1#*=}"
      shift
      ;;
    --notary-profile)
      [ $# -ge 2 ] || { printf 'error: --notary-profile requires a value\n' >&2; exit 2; }
      notary_profile="$2"
      shift 2
      ;;
    --notary-profile=*)
      notary_profile="${1#*=}"
      shift
      ;;
    --no-build)
      skip_build=1
      shift
      ;;
    --out)
      [ $# -ge 2 ] || { printf 'error: --out requires a value\n' >&2; exit 2; }
      out_dmg="$2"
      shift 2
      ;;
    --out=*)
      out_dmg="${1#*=}"
      shift
      ;;
    *)
      printf 'error: unknown argument: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

if [ -n "$notary_profile" ] && { [ -z "$sign_identity" ] || [ "$sign_identity" = "-" ]; }; then
  printf 'error: LM_NOTARY_PROFILE / --notary-profile requires a Developer ID signing identity\n' >&2
  exit 2
fi

if [ "$skip_build" -eq 0 ]; then
  LM_SIGN_IDENTITY="$sign_identity" LM_NOTARY_PROFILE="$notary_profile" ./build.sh
fi

APP="build/Lots Markdown.app"
[ -d "$APP" ] || { printf 'error: %s not found\n' "$APP" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
STAGE=build/dmg
DMG="${out_dmg:-build/LotsMarkdown-$VERSION.dmg}"
rm -rf "$STAGE" "$DMG" && mkdir -p "$STAGE" "$(dirname "$DMG")"
/usr/bin/ditto "$APP" "$STAGE/Lots Markdown.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Lots Markdown $VERSION" -srcfolder "$STAGE" -fs HFS+ -format ULFO "$DMG"
rm -rf "$STAGE"

if [ -n "$sign_identity" ] && [ "$sign_identity" != "-" ]; then
  /usr/bin/codesign --force --timestamp --sign "$sign_identity" "$DMG"
  /usr/bin/codesign --verify --verbose=2 "$DMG"
fi

if [ -n "$notary_profile" ]; then
  ./notarize.sh --notary-profile "$notary_profile" "$DMG"
fi

echo "built $DMG ($(du -h "$DMG" | cut -f1))"
