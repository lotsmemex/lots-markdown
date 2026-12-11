#!/bin/sh
# Archives LotsMarkdown.xcodeproj for generic/platform=iOS (Release).
# Usage:
#   LM_DEVELOPMENT_TEAM=<TEAM_ID> ./archive.sh [--export-ipa | --upload]
#   ./archive.sh --team-id <TEAM_ID> [--archive-path PATH] [--export-ipa | --upload]
#   ./archive.sh --unsigned [--archive-path PATH]
# Set LM_IOS_SIGN_IDENTITY="Apple Distribution" if archiving without a registered test device.
set -eu
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$HOME/.local/bin:$PATH"

team_id="${LM_DEVELOPMENT_TEAM:-}"
sign_identity="${LM_IOS_SIGN_IDENTITY:-}"
unsigned=0
export_mode=""
archive_path="build/LotsMarkdown.xcarchive"
export_path="build/export"

while [ $# -gt 0 ]; do
  case "$1" in
    --team-id)
      [ $# -ge 2 ] || { printf 'error: --team-id requires a value\n' >&2; exit 2; }
      team_id="$2"
      shift 2
      ;;
    --team-id=*)
      team_id="${1#*=}"
      shift
      ;;
    --unsigned)
      unsigned=1
      shift
      ;;
    --export-ipa)
      export_mode="export"
      shift
      ;;
    --upload)
      export_mode="upload"
      shift
      ;;
    --archive-path)
      [ $# -ge 2 ] || { printf 'error: --archive-path requires a value\n' >&2; exit 2; }
      archive_path="$2"
      shift 2
      ;;
    --archive-path=*)
      archive_path="${1#*=}"
      shift
      ;;
    --export-path)
      [ $# -ge 2 ] || { printf 'error: --export-path requires a value\n' >&2; exit 2; }
      export_path="$2"
      shift 2
      ;;
    --export-path=*)
      export_path="${1#*=}"
      shift
      ;;
    *)
      printf 'error: unknown argument: %s\n' "$1" >&2
      exit 2
      ;;
  esac
done

if [ "$unsigned" -eq 0 ] && [ -z "$team_id" ]; then
  printf 'error: set LM_DEVELOPMENT_TEAM / --team-id <TEAM_ID>, or pass --unsigned for an unsigned archive\n' >&2
  exit 2
fi

if [ "$unsigned" -eq 1 ] && [ -n "$export_mode" ]; then
  printf 'error: --export-ipa / --upload cannot be combined with --unsigned\n' >&2
  exit 2
fi

rm -rf "$archive_path"
mkdir -p "$(dirname "$archive_path")"

if [ "$unsigned" -eq 1 ]; then
  xcodebuild \
    -project LotsMarkdown.xcodeproj \
    -scheme LotsMarkdown \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$archive_path" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    archive
elif [ -n "$sign_identity" ]; then
  xcodebuild \
    -project LotsMarkdown.xcodeproj \
    -scheme LotsMarkdown \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$archive_path" \
    DEVELOPMENT_TEAM="$team_id" \
    CODE_SIGN_STYLE=Automatic \
    CODE_SIGN_IDENTITY="$sign_identity" \
    -allowProvisioningUpdates \
    archive
else
  xcodebuild \
    -project LotsMarkdown.xcodeproj \
    -scheme LotsMarkdown \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -archivePath "$archive_path" \
    DEVELOPMENT_TEAM="$team_id" \
    CODE_SIGN_STYLE=Automatic \
    -allowProvisioningUpdates \
    archive
fi

printf 'archived %s\n' "$archive_path"

if [ -n "$export_mode" ]; then
  tmp_plist=$(mktemp "${TMPDIR:-/tmp}/lm-export-options.XXXXXX.plist")
  trap 'rm -f -- "$tmp_plist"' EXIT
  cat > "$tmp_plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>destination</key><string>${export_mode}</string>
  <key>method</key><string>app-store-connect</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>${team_id}</string>
  <key>stripSwiftSymbols</key><true/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
EOF
  rm -rf "$export_path"
  xcodebuild \
    -exportArchive \
    -archivePath "$archive_path" \
    -exportPath "$export_path" \
    -exportOptionsPlist "$tmp_plist" \
    -allowProvisioningUpdates
  if [ "$export_mode" = "upload" ]; then
    printf 'uploaded %s to App Store Connect\n' "$archive_path"
  else
    printf 'exported IPA to %s\n' "$export_path"
  fi
fi
