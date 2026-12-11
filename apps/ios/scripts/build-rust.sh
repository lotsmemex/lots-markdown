#!/bin/sh
# Xcode pre-build script: builds apps/render-stub as a static library for the active iOS SDK
# and places liblots_render_stub.a in $DERIVED_FILE_DIR.
set -eu

export PATH="$HOME/.local/bin:$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

command -v cargo >/dev/null 2>&1 || {
  echo "error: cargo not found on PATH ($PATH)" >&2
  exit 1
}

MANIFEST="$SRCROOT/../render-stub/Cargo.toml"
OUT_LIB="$DERIVED_FILE_DIR/liblots_render_stub.a"
mkdir -p "$DERIVED_FILE_DIR"

platform="${PLATFORM_NAME:-iphoneos}"
archs="${ARCHS:-arm64}"

targets=""
case "$platform" in
  iphoneos)
    targets="aarch64-apple-ios"
    ;;
  iphonesimulator)
    for arch in $archs; do
      case "$arch" in
        arm64) targets="$targets aarch64-apple-ios-sim" ;;
        x86_64) targets="$targets x86_64-apple-ios" ;;
        *) echo "error: unsupported simulator arch: $arch" >&2; exit 1 ;;
      esac
    done
    ;;
  *)
    echo "error: unsupported PLATFORM_NAME: $platform" >&2
    exit 1
    ;;
esac

built_libs=""
count=0
for target in $targets; do
  if command -v rustup >/dev/null 2>&1; then
    if ! rustup target list --installed | grep -Fxq "$target"; then
      echo "error: missing Rust target $target (install with: rustup target add $target)" >&2
      exit 1
    fi
  fi
  env -u SDKROOT \
      -u IPHONEOS_DEPLOYMENT_TARGET \
      -u TVOS_DEPLOYMENT_TARGET \
      -u WATCHOS_DEPLOYMENT_TARGET \
      -u XROS_DEPLOYMENT_TARGET \
      -u TOOLCHAINS \
      -u CFLAGS \
      -u CXXFLAGS \
      -u LDFLAGS \
      cargo build --release --locked --target "$target" --manifest-path "$MANIFEST"
  lib="$SRCROOT/../render-stub/target/$target/release/liblots_render_stub.a"
  built_libs="$built_libs $lib"
  count=$((count + 1))
done

if [ "$count" -eq 1 ]; then
  # shellcheck disable=SC2086
  cp $built_libs "$OUT_LIB"
else
  # shellcheck disable=SC2086
  xcrun lipo -create $built_libs -output "$OUT_LIB"
fi
