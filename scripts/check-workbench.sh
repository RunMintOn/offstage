#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build
bin="$(swift build --show-bin-path)"
export OFFSTAGE_RUNTIME_DIR="$(mktemp -d /tmp/offstage-web.XXXXXX)"
run="$OFFSTAGE_RUNTIME_DIR"
printf '工作台验证产物：%s\n' "$run"

recording="4E422971-8F67-4331-801D-8733153C0C0C"
step="A95BF648-FF83-46C0-80A9-067906CEE635"
fixture="$run/recordings/$recording"
mkdir -p "$fixture"
ffmpeg -v error -f lavfi -i color=c=blue:s=320x180:r=24 \
  -vf "drawbox=c=orange:t=fill:enable='gte(t,2)'" -t 5 -c:v libx264 -pix_fmt yuv420p "$fixture/video.mp4"
ffmpeg -v error -ss 2 -i "$fixture/video.mp4" -frames:v 1 "$fixture/$step.png"
jq -n --arg id "$recording" --arg path "$fixture/video.mp4" --arg image "$fixture/$step.png" \
  '{id:$id,path:$path,started:800000000,state:"saved",duration:5,
    steps:[{summary:"校验失败",time:800000002,imagePath:$image,videoOffset:2}]}' >"$fixture/recording.json"

host=
occupant=
trap 'if [[ -n "$host" ]]; then kill "$host" 2>/dev/null || true; wait "$host" 2>/dev/null || true; fi
      if [[ -n "$occupant" ]]; then kill "$occupant" 2>/dev/null || true; fi' EXIT

start_host() {
  "${OFFSTAGE_TEST_HOST:-$bin/offstage-host}" --headless >>"$run/host.log" 2>&1 &
  host=$!
  for ((i=0; i<40; i++)); do
    if [[ -f "$run/host.pid" && $(<"$run/host.pid") == "$host" ]]; then return; fi
    sleep .05
  done
  echo "宿主启动超时，见 $run/host.log" >&2
  return 1
}

stop_host() {
  kill "$host"
  wait "$host"
  host=
}

await_workbench() {
  for ((i=0; i<40; i++)); do
    if curl -fsS --max-time 1 "$1/api/state" 2>/dev/null | jq -e --arg id "$recording" \
      'any(.recordings[]; .id == $id)' >/dev/null; then return; fi
    sleep .05
  done
  echo "宿主重启后工作台未恢复 $1" >&2
  return 1
}

start_host
url="$("$bin/offstage" workbench | jq -er '.url')"
lsof -nP -a -p "$host" -iTCP -sTCP:LISTEN | grep -F "127.0.0.1:${url##*:} (LISTEN)" >/dev/null
stop_host
start_host
await_workbench "$url"

stop_host
nc -lk 127.0.0.1 "${url##*:}" </dev/null >"$run/occupant.log" 2>&1 &
occupant=$!
for ((i=0; i<40; i++)); do
  if lsof -nP -a -p "$occupant" -iTCP -sTCP:LISTEN >/dev/null; then break; fi
  sleep .05
done
lsof -nP -a -p "$occupant" -iTCP -sTCP:LISTEN | grep -F "127.0.0.1:${url##*:} (LISTEN)" >/dev/null
start_host
new_url="$("$bin/offstage" workbench | jq -er '.url')"
[[ "$new_url" != "$url" ]]
kill "$occupant"
wait "$occupant" || true
occupant=

stop_host
start_host
await_workbench "$new_url"
printf '工作台重启恢复和端口冲突通过。原地址 %s，新地址 %s\n' "$url" "$new_url"
url="$new_url"
[[ "$(curl -s -o /dev/null -w '%{http_code}' "$url/api/live.jpg")" == 409 ]]
[[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: offstage.test' "$url/api/state")" == 403 ]]
[[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=0-1' "$url/media/video/$recording")" == 206 ]]
node scripts/check-workbench.mjs "$url" "$run"
