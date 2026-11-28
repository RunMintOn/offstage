#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build
bin="$(swift build --show-bin-path)"
export OFFSTAGE_RUNTIME_DIR="$(mktemp -d /tmp/offstage-cli.XXXXXX)"
"$bin/offstage-host" --headless >"$OFFSTAGE_RUNTIME_DIR/host.log" 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true; wait "$host" 2>/dev/null || true' EXIT

for ((i=0; i<40; i++)); do
  [[ ! -S "$OFFSTAGE_RUNTIME_DIR/control.sock" ]] || break
  sleep .05
done

"$bin/offstage" status >"$OFFSTAGE_RUNTIME_DIR/status.json"
jq -e '.active == false and .ok == true and (.displaysHaveSeparateSpaces | type == "boolean")' \
  "$OFFSTAGE_RUNTIME_DIR/status.json" >/dev/null

if "$bin/offstage" screenshot -o "$OFFSTAGE_RUNTIME_DIR/frame.png" >"$OFFSTAGE_RUNTIME_DIR/error.json"; then
  echo 'screenshot succeeded without an active virtual display' >&2
  exit 1
fi
jq -e '.ok == false and .error == {
  code: "display_inactive", message: "Enable the offstage virtual display first."
}' "$OFFSTAGE_RUNTIME_DIR/error.json" >/dev/null
[[ ! -e "$OFFSTAGE_RUNTIME_DIR/frame.png" ]]

if "$bin/offstage" permissions >"$OFFSTAGE_RUNTIME_DIR/permissions.json"; then
  echo 'headless host claimed to open the permission window' >&2
  exit 1
fi
jq -e '.error.code == "menu_unavailable"' "$OFFSTAGE_RUNTIME_DIR/permissions.json" >/dev/null

"$bin/offstage" recordings >"$OFFSTAGE_RUNTIME_DIR/recordings.json"
jq -e '.recordings == []' "$OFFSTAGE_RUNTIME_DIR/recordings.json" >/dev/null
if "$bin/offstage" record start >"$OFFSTAGE_RUNTIME_DIR/start-recording.json"; then
  echo 'recording started without an active virtual display' >&2
  exit 1
fi
jq -e '.error.code == "display_inactive"' "$OFFSTAGE_RUNTIME_DIR/start-recording.json" >/dev/null
[[ ! -e "$OFFSTAGE_RUNTIME_DIR/recordings" ]]

if "$bin/offstage" handoff begin --window 31 >"$OFFSTAGE_RUNTIME_DIR/handoff.json"; then
  echo 'handoff accepted an operation without an active virtual display' >&2
  exit 1
fi
jq -e '.error.code == "display_inactive"' "$OFFSTAGE_RUNTIME_DIR/handoff.json" >/dev/null

printf 'CLI checks passed. Artifacts: %s\n' "$OFFSTAGE_RUNTIME_DIR"
