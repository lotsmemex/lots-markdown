#!/bin/sh
# Submits a Developer ID signed macOS .app or .dmg to Apple's notary service,
# waits for acceptance, staples the notarization ticket, and verifies the result.
# Usage: LM_NOTARY_PROFILE=<profile> ./notarize.sh [--notary-profile PROFILE] <path>
set -eu

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

profile="${LM_NOTARY_PROFILE:-}"
target=""

while [ $# -gt 0 ]; do
  case "$1" in
    --notary-profile)
      [ $# -ge 2 ] || { printf 'error: --notary-profile requires a value\n' >&2; exit 2; }
      profile="$2"
      shift 2
      ;;
    --notary-profile=*)
      profile="${1#*=}"
      shift
      ;;
    -*)
      printf 'error: unknown option: %s\n' "$1" >&2
      exit 2
      ;;
    *)
      if [ -n "$target" ]; then
        printf 'error: unexpected argument: %s\n' "$1" >&2
        exit 2
      fi
      target="$1"
      shift
      ;;
  esac
done

[ -n "$profile" ] || { printf 'error: set LM_NOTARY_PROFILE or pass --notary-profile\n' >&2; exit 2; }
[ -n "$target" ] && [ -e "$target" ] || { printf 'error: target not found: %s\n' "${target:-<missing>}" >&2; exit 2; }

tmp_dir=""
cleanup() {
  if [ -n "$tmp_dir" ]; then
    rm -rf "$tmp_dir"
  fi
}
trap cleanup EXIT

submit_path="$target"
kind="other"
case "$target" in
  *.app)
    kind="app"
    tmp_dir=$(mktemp -d)
    submit_path="$tmp_dir/notarize-app.zip"
    /usr/bin/ditto -c -k --norsrc --keepParent "$target" "$submit_path"
    ;;
  *.dmg)
    kind="dmg"
    ;;
  *)
    printf 'error: unsupported target (expected .app or .dmg): %s\n' "$target" >&2
    exit 2
    ;;
esac

printf 'Submitting %s for notarization...\n' "$target"
attempt=1
max_attempts=3
json=""
status=""
submission_id=""
while [ "$attempt" -le "$max_attempts" ]; do
  if json=$(xcrun notarytool submit "$submit_path" --keychain-profile "$profile" --wait --output-format json 2>&1); then
    status=$(printf '%s' "$json" | /usr/bin/plutil -extract status raw -o - - 2>/dev/null || true)
    submission_id=$(printf '%s' "$json" | /usr/bin/plutil -extract id raw -o - - 2>/dev/null || true)
    break
  fi
  if [ "$attempt" -lt "$max_attempts" ]; then
    printf 'notarytool attempt %d/%d failed, retrying in 5s...\n%s\n' "$attempt" "$max_attempts" "$json" >&2
    sleep 5
    attempt=$((attempt + 1))
  else
    printf 'error: notarytool submit failed after %d attempts:\n%s\n' "$max_attempts" "$json" >&2
    exit 1
  fi
done

if [ "$status" != "Accepted" ]; then
  printf 'error: notarization failed (status=%s, id=%s)\n' "${status:-unknown}" "${submission_id:-unknown}" >&2
  printf '%s\n' "$json" >&2
  if [ -n "$submission_id" ]; then
    xcrun notarytool log "$submission_id" --keychain-profile "$profile" >&2 || true
  fi
  exit 1
fi

xcrun stapler staple "$target"
xcrun stapler validate "$target"

if [ "$kind" = "app" ]; then
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$target"
  /usr/sbin/spctl -a -t exec -vv "$target"
elif [ "$kind" = "dmg" ]; then
  /usr/bin/codesign --verify --verbose=2 "$target"
  /usr/sbin/spctl -a -t open --context context:primary-signature -vv "$target"
fi

printf 'notarized and stapled %s (submission %s)\n' "$target" "$submission_id"
