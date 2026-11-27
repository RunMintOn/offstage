#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
app="${OFFSTAGE_DOGFOOD_APP:-}"
mode="${1:-}"
if [[ -n "$mode" && "$mode" != --reuse-display && "$mode" != --crash-recovery ]]; then
  echo '用法：bash scripts/dogfood.sh [--reuse-display|--crash-recovery]' >&2
  exit 2
fi
if [[ "$mode" != --reuse-display && -z "$app" ]]; then
  app="$(bash scripts/build-app.sh)"
fi
swift build >&2
bin="$(swift build --show-bin-path)"
cli="$bin/offstage"
run="$(mktemp -d /tmp/offstage-dogfood.XXXXXX)"
fixture=
host=
enabled=
first=
recording=
operation=
taken=

cleanup() {
  if [[ -n "$operation" ]]; then
    "$cli" handoff end --window "$first" --operation "$operation" >"$run/final-handoff.json" || true
  fi
  if [[ -n "$recording" ]]; then
    "$cli" record stop >"$run/final-record.json" || true
  fi
  if [[ "$mode" == --reuse-display && -n "$first" && -z "$taken" ]]; then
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

start_host() {
  rm -f "$run/host.pid"
  open -gn "$app" --env "OFFSTAGE_RUNTIME_DIR=$run" --args --inactive
  for ((i=0; i<80; i++)); do
    [[ ! -f "$run/host.pid" ]] || break
    sleep .05
  done
  host="$(<"$run/host.pid")"
}

if [[ "$mode" != --reuse-display ]]; then
  export OFFSTAGE_RUNTIME_DIR="$run"
  start_host
fi
"$cli" status >"$run/status.json"
if ! jq -e '.permissions.accessibility and .permissions.screenRecording' "$run/status.json" >/dev/null; then
  echo '请从 offstage 菜单栏打开授权面板，完成两项授权后重跑。' >&2
  exit 1
fi
if [[ "$mode" == --reuse-display ]]; then
  display="$(jq -er 'select(.active).display.id' "$run/status.json")"
  display_state="$run/status.json"
  if [[ "${OFFSTAGE_DOGFOOD_RECORD:-}" == 1 ]] && jq -e '.recording != null' "$run/status.json" >/dev/null; then
    echo '已有录屏。请结束录屏后再运行这项测试。' >&2
    exit 1
  fi
fi

"$bin/offstage-fixture" >"$run/fixture.log" 2>&1 &
fixture=$!
fixture_windows() {
  "$cli" windows | jq --argjson pid "$fixture" '.windows |= map(select(.pid == $pid))'
}
wait_for_fixture_windows() {
  local output="$1" i
  shift
  for ((i=0; i<40; i++)); do
    fixture_windows >"$output"
    if jq -e "$@" "$output" >/dev/null; then return 0; fi
    sleep .1
  done
  return 1
}
"$cli" wait "$fixture" >"$run/wait.json"
wait_for_fixture_windows "$run/before.json" \
  '[.windows[] | select((.title // "") | startswith("offstage fixture"))] | length == 2' || {
  printf '未看到两个测试窗口。见 %s/before.json\n' "$run" >&2
  exit 1
}
first="$(jq -er --argjson pid "$fixture" \
  '.windows[] | select(.pid == $pid and .title == "offstage fixture · PRIMARY") | .id' "$run/before.json")"
second="$(jq -er --argjson pid "$fixture" \
  '.windows[] | select(.pid == $pid and .title == "offstage fixture · SECONDARY") | .id' "$run/before.json")"

if [[ "$mode" != --reuse-display ]]; then
  enabled=1
  "$cli" enable >"$run/enable.json"
  display="$(jq -er '.display.id' "$run/enable.json")"
  display_state="$run/enable.json"
fi
"$cli" place --window "$first" >"$run/place.json"
wait_for_fixture_windows "$run/after-place.json" \
  --argjson first "$first" --argjson second "$second" --argjson display "$display" \
  --slurpfile before "$run/before.json" '
  (.windows[] | select(.id == $first).displayID) == $display
  and (.windows[] | select(.id == $second).frame) == ($before[0].windows[] | select(.id == $second).frame)
' || {
  printf 'WindowServer 未报告目标窗口搬入且另一窗口留在原位。见 %s/after-place.json\n' "$run" >&2
  exit 1
}

"$cli" screenshot --window "$first" -o "$run/window.png" >"$run/screenshot.json"
swift scripts/assert-frame.swift "$run/window.png"
if [[ "$mode" == --crash-recovery ]]; then
  kill -KILL "$host"
  host=
  enabled=
  start_host
  fixture_windows >"$run/after-crash.json"
  if ! jq -e --argjson id "$first" --argjson display "$display" '
    .windows[] | select(.id == $id and .displayID != null and .displayID != $display)
  ' "$run/after-crash.json" >/dev/null; then
    printf '系统没有自动显示目标窗口，接着验证 offstage 从位置记录恢复。\n'
  fi
  enabled=1
  "$cli" enable >"$run/recover.json"
  wait_for_fixture_windows "$run/after-recover.json" \
    --argjson id "$first" --slurpfile before "$run/before.json" '
      (.windows[] | select(.id == $id).frame) == ($before[0].windows[] | select(.id == $id).frame)
    ' || {
    echo 'offstage 重启后未能把测试窗口恢复到物理屏原位。' >&2
    exit 1
  }
  jq -e '.display.id != null' "$run/recover.json" >/dev/null
  printf '进程异常退出后，重启 offstage 可将窗口恢复到物理屏原位，再次启用虚拟屏。\n'
  exit 0
fi
if [[ "${OFFSTAGE_DOGFOOD_RECORD:-}" == 1 ]]; then
  url="$("$cli" workbench | jq -er '.url')"
  read -r x y < <(jq -r --slurpfile state "$display_state" '
    $state[0].display.frame as [[$dx, $dy], [$dw, $dh]] |
    .windows[0].frame as [[$x, $y], [$w, $h]] |
    "\(($x + $w/4 - $dx)/$dw) \(($y + $h/3 - $dy)/$dh)"
  ' "$run/place.json")
  "$cli" record start >"$run/record-start.json"
  recording="$(jq -er '.recording.id' "$run/record-start.json")"
  curl --fail --silent --show-error "$url/api/live.jpg" -o "$run/live-blue.jpg"
  swift scripts/assert-frame.swift "$run/live-blue.jpg" blue "$x" "$y"
  kill -USR1 "$fixture"
  for ((i=0; i<10; i++)); do
    curl --fail --silent --show-error "$url/api/live.jpg" -o "$run/live-green.jpg"
    if swift scripts/assert-frame.swift "$run/live-green.jpg" green "$x" "$y" 2>"$run/live-green.log"; then break; fi
    sleep .15
  done
  if [[ "$i" == 10 ]]; then
    printf '工作台未读到变色后的测试窗口。见 %s/live-green.log\n' "$run" >&2
    exit 1
  fi
  "$cli" mark '目标窗口已变绿' >"$run/mark.json"
fi
if [[ "${OFFSTAGE_DOGFOOD_HANDOFF:-}" == 1 ]]; then
  "$cli" handoff begin --window "$first" >"$run/handoff-begin.json"
  operation="$(jq -er '.operation' "$run/handoff-begin.json")"
  jq -e --argjson id "$first" --argjson pid "$fixture" --argjson display "$display" '
    .windows | length == 1 and .[0].id == $id and .[0].pid == $pid and .[0].displayID == $display
  ' "$run/handoff-begin.json" >/dev/null
  "$cli" handoff take --window "$first" >"$run/handoff-wait.json"
  jq -e '.handoffs[0].state == "waiting" and .windows == []' "$run/handoff-wait.json" >/dev/null
  fixture_windows >"$run/handoff-still-placed.json"
  jq -e --argjson id "$first" --argjson display "$display" \
    '.windows[] | select(.id == $id and .displayID == $display)' "$run/handoff-still-placed.json" >/dev/null
  if "$cli" handoff begin --window "$first" >"$run/handoff-denied.json"; then
    echo '等待取回时接受了新的操作。' >&2
    exit 1
  fi
  jq -e '.error.code == "handoff_paused"' "$run/handoff-denied.json" >/dev/null
  "$cli" handoff end --window "$first" --operation "$operation" >"$run/handoff-taken.json"
  operation=
  taken=1
  jq -e --argjson id "$first" --slurpfile before "$run/before.json" '
    .handoffs[0].state == "taken" and
    .windows[0].frame == ($before[0].windows[] | select(.id == $id).frame)
  ' "$run/handoff-taken.json" >/dev/null
  "$cli" handoff resume --window "$first" >"$run/handoff-resumed.json"
  taken=
  jq -e --argjson display "$display" '.handoffs == [] and .windows[0].displayID == $display and .handoffRevision != null' \
    "$run/handoff-resumed.json" >/dev/null

  kill -USR2 "$fixture"
  for ((i=0; i<40; i++)); do
    if "$cli" handoff begin --window "$first" >"$run/handoff-sheet.json"; then
      operation="$(jq -er '.operation' "$run/handoff-sheet.json")"
      "$cli" handoff end --window "$first" --operation "$operation" >"$run/handoff-before-sheet.json"
      operation=
    elif jq -e '.error.code == "window_blocked"' "$run/handoff-sheet.json" >/dev/null; then
      break
    else
      jq . "$run/handoff-sheet.json" >&2
      exit 1
    fi
    sleep .05
  done
  if [[ "$i" == 40 ]]; then
    echo '工作表打开后仍接受 Agent 操作。' >&2
    exit 1
  fi
  kill -USR2 "$fixture"
  for ((i=0; i<40; i++)); do
    if "$cli" handoff begin --window "$first" >"$run/handoff-after-sheet.json"; then
      operation="$(jq -er '.operation' "$run/handoff-after-sheet.json")"
      "$cli" handoff end --window "$first" --operation "$operation" >"$run/handoff-after-sheet-end.json"
      operation=
      break
    fi
    if ! jq -e '.error.code == "window_blocked"' "$run/handoff-after-sheet.json" >/dev/null; then
      jq . "$run/handoff-after-sheet.json" >&2
      exit 1
    fi
    sleep .05
  done
  if [[ "$i" == 40 ]]; then
    echo '工作表关闭后仍阻止 Agent 操作。' >&2
    exit 1
  fi
fi
"$cli" release --window "$first" >"$run/release.json"
first_frame="$(jq -cer --argjson id "$first" '.windows[] | select(.id == $id).frame' "$run/before.json")"
target="$first"
first=
wait_for_fixture_windows "$run/after-release.json" --argjson id "$target" --argjson frame "$first_frame" \
  '.windows[] | select(.id == $id and .frame == $frame)' || {
  printf 'WindowServer 没有报告窗口回到原位。见 %s/after-release.json\n' "$run" >&2
  exit 1
}
if [[ -n "$recording" ]]; then
  "$cli" record stop >"$run/record-stop.json"
  recording_id="$recording"
  recording=
  video="$(jq -er 'select(.recording.state == "saved").path' "$run/record-stop.json")"
  ffprobe -v error -show_streams -show_format -of json "$video" >"$run/video.json"
  jq -e '(.format.duration | tonumber) > 0 and
    ([.streams[] | .codec_type] == ["video"])' "$run/video.json" >/dev/null
  "$cli" recordings >"$run/recordings.json"
  offset="$(jq -er --arg id "$recording_id" --slurpfile video "$run/video.json" '
    (.recordings[] | select(.id == $id).steps[0]) as $step |
    $step | select(.summary == "目标窗口已变绿" and (.videoOffset | type == "number") and
    .videoOffset >= 0 and .videoOffset < ($video[0].format.duration | tonumber)) | .videoOffset
  ' "$run/recordings.json")"
  swift scripts/assert-frame.swift "$(jq -er '.step.imagePath' "$run/mark.json")" green "$x" "$y"
  ffmpeg -v error -i "$video" -vf "select=lte(t\\,$offset)" -fps_mode vfr -update 1 "$run/video-at-step.png"
  swift scripts/assert-frame.swift "$run/video-at-step.png" green "$x" "$y"
  node scripts/check-workbench.mjs "$url" "$run" "$recording_id" "$offset" "目标窗口已变绿"
fi
if [[ "$mode" != --reuse-display ]]; then
  "$cli" disable >"$run/disable.json"
  enabled=
fi
"$cli" status >"$run/done.json"
if [[ "$mode" == --reuse-display ]]; then
  jq -e --argjson display "$display" '.active and .display.id == $display' "$run/done.json" >/dev/null
else
  jq -e '.active == false' "$run/done.json" >/dev/null
fi
printf '单窗口搬运、截图和取回通过。\n'
if [[ "${OFFSTAGE_DOGFOOD_HANDOFF:-}" == 1 ]]; then
  printf '操作登记、取回等待、显式恢复及工作表阻塞通过。\n'
fi
if [[ "${OFFSTAGE_DOGFOOD_RECORD:-}" == 1 ]]; then
  printf '录屏、步骤记录与视频时间验证通过：%s\n' "$video"
fi
