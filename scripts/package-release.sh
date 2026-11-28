#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
case "${1:-}" in
  --local) local_build=1 ;;
  "") local_build=0 ;;
  *) echo '用法：bash scripts/package-release.sh [--local]' >&2; exit 2 ;;
esac
if [[ "$(uname -m)" != arm64 ]]; then
  echo '首发包请在 Apple Silicon 的原生终端中构建。' >&2
  exit 1
fi

version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
asset="offstage-${version}-arm64.zip"
if [[ "$local_build" == 1 ]]; then
  asset="offstage-${version}-arm64-local.zip"
  identity=-
  homepage="https://github.com/RunMintOn/offstage"
else
  identity="${OFFSTAGE_SIGN_IDENTITY:?请设置 Developer ID Application 证书名称}"
  [[ "$identity" == "Developer ID Application: "* ]] || { echo '发版需要 Developer ID Application 证书。' >&2; exit 2; }
  : "${OFFSTAGE_NOTARY_PROFILE:?请设置 notarytool 钥匙串 profile}"
  : "${OFFSTAGE_GITHUB_REPO:?请设置 GitHub 仓库 OWNER/REPO}"
  homepage="https://github.com/$OFFSTAGE_GITHUB_REPO"
  url="$homepage/releases/download/v$version/$asset"
fi

mkdir -p .build/releases
out=$(mktemp -d "$PWD/.build/releases/v${version}.XXXXXX")
printf '构建目录 %s\n' "$out" >&2
if [[ "$local_build" == 1 ]]; then
  url=$(/usr/bin/ruby -ruri -e 'puts "file://#{URI::DEFAULT_PARSER.escape(ARGV[0], /[^A-Za-z0-9\/._~-]/)}"' "$out/$asset")
fi
app="$out/payload/offstage.app"
OFFSTAGE_BUILD_CONFIGURATION=release OFFSTAGE_APP_PATH="$app" \
  OFFSTAGE_SIGN_IDENTITY="$identity" OFFSTAGE_DISTRIBUTION="$((1 - local_build))" bash scripts/build-app.sh >&2
codesign --verify --deep --strict "$app"

if [[ "$local_build" == 0 ]]; then
  submission="$out/payload/notary-input.zip"
  ditto -c -k --keepParent "$app" "$submission"
  xcrun notarytool submit "$submission" --keychain-profile "$OFFSTAGE_NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
fi

ditto -c -k --keepParent "$app" "$out/$asset"
(
  cd "$out"
  shasum -a 256 "$asset" > "$asset.sha256"
)
sha=$(awk '{print $1}' "$out/$asset.sha256")
/usr/bin/sed -e "s|@VERSION@|$version|g" -e "s|@SHA256@|$sha|g" \
  -e "s|@URL@|$url|g" -e "s|@HOMEPAGE@|$homepage|g" release/offstage.rb.in > "$out/offstage.rb"
printf '%s\n' "$out"
