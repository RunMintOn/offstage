#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build >&2
bin="$(swift build --show-bin-path)"
app="${OFFSTAGE_APP_PATH:-$PWD/.build/offstage.app}"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin/offstage-host" "$app/Contents/MacOS/offstage-host"
mkdir -p "$app/Contents/Resources"
ditto "$bin/offstage_OffstageHost.bundle" "$app/Contents/Resources/offstage_OffstageHost.bundle"
codesign --force --sign "${OFFSTAGE_SIGN_IDENTITY:--}" "$app" >&2
printf '%s\n' "$app"
