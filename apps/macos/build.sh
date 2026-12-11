#!/bin/sh
# Builds build/Lots Markdown.app (Apple Silicon, release) on core/'s UniFFI binding.
# Optional signing & notarization (defaults to ad-hoc open-source build when unset):
#   LM_SIGN_IDENTITY="Developer ID Application: ..." ./build.sh
#   LM_SIGN_IDENTITY="..." LM_NOTARY_PROFILE="<keychain-profile>" ./build.sh
# Usage: ./build.sh [--sign-identity ID] [--notary-profile PROFILE]
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

sign_identity="${LM_SIGN_IDENTITY:-}"
notary_profile="${LM_NOTARY_PROFILE:-}"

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

CORE=../../core
cargo build --release --locked --features bindings --manifest-path "$CORE/Cargo.toml"
BINDINGS=build/bindings
rm -rf "$BINDINGS" && mkdir -p "$BINDINGS"
(cd "$CORE" && cargo run -q --release --locked --features bindings --bin uniffi-bindgen -- generate \
  target/release/liblots_markdown_core.dylib --language swift --out-dir "$OLDPWD/$BINDINGS")
APP="build/Lots Markdown.app"
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for px in 16 32 128 256 512; do
  sips -z $px $px AppIcon/icon-1024.png --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) AppIcon/icon-1024.png --out "$ICONSET/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
# Document icons shown in Finder for the file types in Info.plist.
xcrun swiftc -O AppIcon/make-doc-icon.swift -o build/make-doc-icon
for kind in MD TXT SRT; do
  rm -rf "$ICONSET" && mkdir -p "$ICONSET"
  # Each size is drawn on its own: small sizes drop the label and enlarge the mark.
  for px in 16 32 128 256 512; do
    build/make-doc-icon "$kind" $px "$ICONSET/icon_${px}x${px}.png"
    build/make-doc-icon "$kind" $((px * 2)) "$ICONSET/icon_${px}x${px}@2x.png"
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Doc$kind.icns"
done
mkdir -p "$APP/Contents/Resources/Themes" && cp ../../themes/*.css "$APP/Contents/Resources/Themes/"
# The generated LotsMarkdownCore.swift compiles into the app module, so the app calls
# renderHtml(markdown:) without an import.
xcrun swiftc -O -target arm64-apple-macos14 \
  -Xcc -fmodule-map-file="$BINDINGS/LotsMarkdownCoreFFI.modulemap" -I "$BINDINGS" \
  "$BINDINGS/LotsMarkdownCore.swift" Sources/LotsMarkdown/*.swift \
  "$CORE/target/release/liblots_markdown_core.a" \
  -framework AppKit -framework WebKit \
  -o "$APP/Contents/MacOS/LotsMarkdown"
if [ -n "$sign_identity" ] && [ "$sign_identity" != "-" ]; then
  /usr/bin/codesign --force --options runtime --timestamp --sign "$sign_identity" "$APP"
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$APP"
else
  /usr/bin/codesign --force --sign - "$APP"
fi

if [ -n "$notary_profile" ]; then
  ./notarize.sh --notary-profile "$notary_profile" "$APP"
fi
echo "built $APP"
