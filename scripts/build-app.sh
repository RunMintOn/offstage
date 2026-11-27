#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
configuration="${OFFSTAGE_BUILD_CONFIGURATION:-debug}"
swift build -c "$configuration" --product offstage-host >&2
swift build -c "$configuration" --product offstage >&2
bin="$(swift build -c "$configuration" --show-bin-path)"
app="${OFFSTAGE_APP_PATH:-$PWD/.build/offstage.app}"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin/offstage-host" "$app/Contents/MacOS/offstage-host"
cp "$bin/offstage" "$app/Contents/MacOS/offstage"
mkdir -p "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
ditto "$bin/offstage_OffstageHost.bundle" "$app/Contents/Resources/offstage_OffstageHost.bundle"
sign=(--force --sign "${OFFSTAGE_SIGN_IDENTITY:--}")
if [[ "${OFFSTAGE_DISTRIBUTION:-}" == 1 ]]; then
    sign+=(--options runtime --timestamp)
fi
codesign "${sign[@]}" "$app/Contents/MacOS/offstage" >&2
codesign "${sign[@]}" "$app" >&2
printf '%s\n' "$app"
