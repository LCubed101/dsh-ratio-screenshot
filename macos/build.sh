#!/bin/sh
set -eu

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
output_dir=${1:-"$HOME/Applications"}
mkdir -p "$output_dir"
stage=$(mktemp -d /tmp/dsh-ratio-screenshot.XXXXXX)
cleanup() {
  unlink "$stage/小红书比例截图.app/Contents/MacOS/RatioScreenshot" 2>/dev/null || :
  unlink "$stage/小红书比例截图.app/Contents/Info.plist" 2>/dev/null || :
  unlink "$stage/小红书比例截图.app/Contents/_CodeSignature/CodeResources" 2>/dev/null || :
  rmdir "$stage/小红书比例截图.app/Contents/_CodeSignature" "$stage/小红书比例截图.app/Contents/MacOS" \
    "$stage/小红书比例截图.app/Contents" "$stage/小红书比例截图.app" "$stage" 2>/dev/null || :
}
trap cleanup EXIT

app="$stage/小红书比例截图.app"
mkdir -p "$app/Contents/MacOS"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -framework AppKit -framework Carbon -framework ScreenCaptureKit -framework ApplicationServices \
  "$source_dir/main.m" -o "$app/Contents/MacOS/RatioScreenshot"
signing_dir="$HOME/Library/Application Support/比例截图/Signing"
if [ -n "${MACOS_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$MACOS_SIGN_IDENTITY" "$app"
elif [ -f "$signing_dir/identity" ]; then
  keychain="$signing_dir/signing.keychain-db"
  security unlock-keychain -p "$(cat "$signing_dir/password")" "$keychain"
  if ! codesign --force --keychain "$keychain" --sign "$(cat "$signing_dir/identity")" "$app"; then
    security lock-keychain "$keychain"
    exit 1
  fi
  security lock-keychain "$keychain"
else
  codesign --force --sign - "$app"
fi

# Avoid replacing an already stable app identity with an unrelated signature.
installed="$output_dir/小红书比例截图.app"
legacy="$output_dir/比例截图.app"
previous_app="$installed"
if [ ! -e "$installed" ] && [ -e "$legacy" ]; then previous_app="$legacy"; fi
if [ -e "$previous_app" ]; then
  previous=$(codesign -dr - "$previous_app" 2>&1 | sed -n 's/^designated => //p')
  current=$(codesign -dr - "$app" 2>&1 | sed -n 's/^designated => //p')
  if [ -n "$previous" ] && [ "$previous" != "$current" ]; then
    printf '%s\n' "签名身份与已安装版本不同。请使用原签名，或先将旧应用移出安装目录以进行一次性迁移。" >&2
    exit 1
  fi
fi
ditto --norsrc "$app" "$output_dir/小红书比例截图.app"
codesign --verify --strict "$output_dir/小红书比例截图.app"
printf '%s\n' "$output_dir/小红书比例截图.app"
