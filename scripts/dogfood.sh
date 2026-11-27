#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="${OFFSTAGE_DOGFOOD_APP:-}"
reuse="${1:-}"
if [[ "$reuse" != --reuse-display && -z "$app" ]]; then
  app="$(bash scripts/build-app.sh)"
fi
bin="$(swift build --show-bin-path)"
cli="$bin/offstage"
run="$(mktemp -d /tmp/offstage-dogfood.XXXXXX)"
fixture=
host=
enabled=
first=
recording=

cleanup() {
  if [[ -n "$recording" ]]; then
    "$cli" record stop >"$run/final-record.json" || true
  fi
  if [[ "$reuse" == --reuse-display && -n "$first" ]]; then
    "$cli" release --window "$first" >"$run/final-release.json" || true
  elif [[ -n "$enabled" ]]; then
    "$cli" disable >"$run/final-disable.json" || true
  fi
  if [[ -n "$fixture" ]]; then
    kill "$fixture" 2>/dev/null || true
    wait "$fixture" 2>/dev/null || true
  fi
  if [[ -n "$host" ]]; then
    kill -TERM "$host" 2>/dev/null || true
  fi
}
trap cleanup EXIT
printf '本次桌面验证产物：%s\n' "$run"

if [[ "$reuse" != --reuse-display ]]; then
  export OFFSTAGE_RUNTIME_DIR="$run"
  open -gn "$app" --env "OFFSTAGE_RUNTIME_DIR=$run" --args --inactive
  for ((i=0; i<80; i++)); do
    [[ ! -f "$run/host.pid" ]] || break
    sleep .05
  done
  host="$(<"$run/host.pid")"
fi
"$cli" status >"$run/status.json"
if ! jq -e '.permissions.accessibility and .permissions.screenRecording' "$run/status.json" >/dev/null; then
  echo '请从 offstage 菜单栏打开授权面板，完成两项授权后重跑。' >&2
  exit 1
fi
if [[ "$reuse" == --reuse-display ]]; then
  display="$(jq -er 'select(.active).display.id' "$run/status.json")"
fi

"$bin/offstage-fixture" >"$run/fixture.log" 2>&1 &
fixture=$!
fixture_windows() {
  "$cli" windows | jq --argjson pid "$fixture" '.windows |= map(select(.pid == $pid))'
}
"$cli" wait "$fixture" >"$run/wait.json"
for ((i=0; i<40; i++)); do
  fixture_windows >"$run/before.json"
  if jq -e --argjson pid "$fixture" \
    '[.windows[] | select(.pid == $pid and ((.title // "") | startswith("offstage fixture")))] | length == 2' \
    "$run/before.json" >/dev/null; then
    break
  fi
  sleep .05
done
first="$(jq -er --argjson pid "$fixture" \
  '.windows[] | select(.pid == $pid and .title == "offstage fixture · PRIMARY") | .id' "$run/before.json")"
second="$(jq -er --argjson pid "$fixture" \
  '.windows[] | select(.pid == $pid and .title == "offstage fixture · SECONDARY") | .id' "$run/before.json")"

if [[ "$reuse" != --reuse-display ]]; then
  enabled=1
  "$cli" enable >"$run/enable.json"
  display="$(jq -er '.display.id' "$run/enable.json")"
fi
"$cli" place --window "$first" >"$run/place.json"
fixture_windows >"$run/after-place.json"
jq -e --argjson first "$first" --argjson second "$second" --argjson display "$display" \
  --slurpfile before "$run/before.json" '
  (.windows[] | select(.id == $first).displayID) == $display
  and (.windows[] | select(.id == $second).frame) == ($before[0].windows[] | select(.id == $second).frame)
' "$run/after-place.json" >/dev/null

"$cli" screenshot --window "$first" -o "$run/window.png" >"$run/screenshot.json"
swift scripts/assert-frame.swift "$run/window.png"
if [[ "${OFFSTAGE_DOGFOOD_RECORD:-}" == 1 ]]; then
  "$cli" record start >"$run/record-start.json"
  recording="$(jq -er '.recording.id' "$run/record-start.json")"
  "$cli" mark '目标窗口已搬入' >"$run/mark.json"
fi
"$cli" release --window "$first" >"$run/release.json"
fixture_windows >"$run/after-release.json"
jq -e --argjson first "$first" --slurpfile before "$run/before.json" '
  (.windows[] | select(.id == $first).frame) == ($before[0].windows[] | select(.id == $first).frame)
' "$run/after-release.json" >/dev/null
first=
if [[ -n "$recording" ]]; then
  "$cli" record stop >"$run/record-stop.json"
  video="$(jq -er 'select(.recording.state == "saved").path' "$run/record-stop.json")"
  ffprobe -v error -show_streams -show_format -of json "$video" >"$run/video.json"
  jq -e '(.format.duration | tonumber) > 0 and
    ([.streams[] | .codec_type] == ["video"])' "$run/video.json" >/dev/null
  "$cli" recordings >"$run/recordings.json"
  jq -e --arg id "$recording" --slurpfile video "$run/video.json" '
    (.recordings[] | select(.id == $id).steps[0]) as $step |
    $step.summary == "目标窗口已搬入" and ($step.videoOffset | type == "number") and
    $step.videoOffset >= 0 and $step.videoOffset < ($video[0].format.duration | tonumber)
  ' "$run/recordings.json" >/dev/null
  [[ -s "$(jq -er '.step.imagePath' "$run/mark.json")" ]]
  recording=
fi
if [[ "$reuse" != --reuse-display ]]; then
  "$cli" disable >"$run/disable.json"
  enabled=
fi
"$cli" status >"$run/done.json"
if [[ "$reuse" == --reuse-display ]]; then
  jq -e --argjson display "$display" '.active and .display.id == $display' "$run/done.json" >/dev/null
else
  jq -e '.active == false' "$run/done.json" >/dev/null
fi
printf '单窗口搬运、截图和取回通过。\n'
if [[ "${OFFSTAGE_DOGFOOD_RECORD:-}" == 1 ]]; then
  printf '录屏、步骤记录与视频时间验证通过：%s\n' "$video"
fi
