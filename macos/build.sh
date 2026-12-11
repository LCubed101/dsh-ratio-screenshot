#!/bin/sh
set -eu

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
output_dir=${1:-"$HOME/Applications"}
mkdir -p "$output_dir"
stage=$(mktemp -d /tmp/dsh-ratio-screenshot.XXXXXX)
cleanup() {
  unlink "$stage/比例截图.app/Contents/MacOS/RatioScreenshot" 2>/dev/null || :
  unlink "$stage/比例截图.app/Contents/Info.plist" 2>/dev/null || :
  unlink "$stage/比例截图.app/Contents/_CodeSignature/CodeResources" 2>/dev/null || :
  rmdir "$stage/比例截图.app/Contents/_CodeSignature" "$stage/比例截图.app/Contents/MacOS" \
    "$stage/比例截图.app/Contents" "$stage/比例截图.app" "$stage" 2>/dev/null || :
}
trap cleanup EXIT

app="$stage/比例截图.app"
mkdir -p "$app/Contents/MacOS"
cp "$source_dir/Info.plist" "$app/Contents/Info.plist"
xcrun clang -fobjc-arc -framework AppKit -framework Carbon \
  "$source_dir/main.m" -o "$app/Contents/MacOS/RatioScreenshot"
codesign --force --sign - "$app"
ditto --norsrc "$app" "$output_dir/比例截图.app"
codesign --verify --strict "$output_dir/比例截图.app"
printf '%s\n' "$output_dir/比例截图.app"
