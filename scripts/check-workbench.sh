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

"${OFFSTAGE_TEST_HOST:-$bin/offstage-host}" --headless >"$run/host.log" 2>&1 &
host=$!
trap 'kill "$host" 2>/dev/null || true; wait "$host" 2>/dev/null || true' EXIT
for ((i=0; i<40; i++)); do
  [[ ! -f "$run/host.pid" ]] || break
  sleep .05
done

url="$("$bin/offstage" workbench | jq -er '.url')"
lsof -nP -a -p "$host" -iTCP -sTCP:LISTEN | grep -F "127.0.0.1:${url##*:} (LISTEN)" >/dev/null
[[ "$(curl -s -o /dev/null -w '%{http_code}' "$url/api/live.jpg")" == 409 ]]
[[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: offstage.test' "$url/api/state")" == 403 ]]
[[ "$(curl -s -o /dev/null -w '%{http_code}' -H 'Range: bytes=0-1' "$url/media/video/$recording")" == 206 ]]
node scripts/check-workbench.mjs "$url" "$run"
