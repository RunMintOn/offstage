#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build
bin="$(swift build --show-bin-path)"
cli="$bin/offstage"
export OFFSTAGE_RUNTIME_DIR="$(mktemp -d /tmp/offstage-display.XXXXXX)"
run="$OFFSTAGE_RUNTIME_DIR"
printf '显示器验证产物：%s\n' "$run"

snapshot() {
  system_profiler SPDisplaysDataType -json | jq -S \
    '[.SPDisplaysDataType[] | .spdisplays_ndrvs[]?] | sort_by(._name)'
}

snapshot >"$run/before.json"
"$bin/offstage-host" --headless >"$run/host.log" 2>&1 &
host=$!
cleanup() {
  kill "$host" 2>/dev/null || true
  wait "$host" 2>/dev/null || true
  [[ -f "$run/after.json" ]] || snapshot >"$run/after.json"
}
trap cleanup EXIT

for ((i=0; i<40; i++)); do
  [[ ! -f "$run/host.pid" ]] || break
  sleep .05
done
"$cli" enable | tee "$run/enable.json"
snapshot >"$run/active.json"
jq -e --slurpfile before "$run/before.json" '
    (map(select(._name != "offstage")) == $before[0])
    and (map(select(._name == "offstage" and .spdisplays_mirror == "spdisplays_off")) | length == 1)
' "$run/active.json" >/dev/null
"$cli" disable >"$run/disable.json"
snapshot >"$run/after.json"
cmp "$run/before.json" "$run/after.json"
printf '虚拟显示器已加入并移除，物理显示器配置保持原样。\n'
