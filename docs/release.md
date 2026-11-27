# 发布 offstage 0.1.0

首发面向 Apple Silicon，App 声明最低版本为 macOS 15。当前已验证 macOS 15.7.9。ZIP 内只有一个 `offstage.app`，内附 `Contents/MacOS/offstage`。Homebrew cask 将 App 放到 `/Applications`，在 Homebrew 的 `bin` 创建 CLI 链接。

## 本地打包

```sh
bash scripts/package-release.sh --local
```

输出到 `.build/releases/`。`-local.zip` 使用临时签名，可在构建目录直接运行 `payload/offstage.app/Contents/MacOS/offstage --help`。生成的 cask 使用本地文件地址。已用 Homebrew 7 在隔离前缀验证安装 App、创建 CLI 链接和卸载。Homebrew 会给本地安装的文件加隔离标记，执行其中临时签名的二进制会触发 macOS「无法验证」弹窗。

## 本机隔离验收

`brew install --cask <本地路径>` 不认路径，会当成 token 去 API 查并报 `No Cask with this name exists`。`brew ruby` 下也取不到调用方的环境变量，参数走 `--` 之后的 `ARGV`。Homebrew 还拒绝以系统临时目录为前缀，所以隔离前缀放在仓库 `.build/`。

```sh
release="$PWD/.build/releases/v0.1.0.fmn8Wt"
run="$PWD/.build/offstage-homebrew.check"
rm -rf "$run" && mkdir -p "$run/prefix/bin" "$run/apps"
ln -s "$(brew --repository)/bin/brew" "$run/prefix/bin/brew"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_CACHE="$run/cache" HOMEBREW_LOGS="$run/logs"
"$run/prefix/bin/brew" ruby -e 'require "cask/installer"; root, release = ARGV.map { |a| Pathname(a) }; cask = Cask::CaskLoader.from_path(release/"offstage.rb", config: Cask::Config.new(explicit: {appdir: root/"apps"})); Cask::Installer.new(cask, require_sha: true).install' -- "$run" "$release"
[[ "$run/apps/offstage.app/Contents/MacOS/offstage" -ef "$run/prefix/bin/offstage" ]]
"$run/prefix/bin/offstage" status | jq -e '.ok and .active and .displaysHaveSeparateSpaces'
"$run/prefix/bin/brew" uninstall --cask offstage
```

验收断言看 `-ef` 的结果和 `status`，不要只看 brew 的安装成功输出。

### 隔离安装的 Gatekeeper 拦截

本地 cask 装出的文件带 `com.apple.quarantine`，临时签名的可执行文件一启动就被拦，弹"无法验证开发者"。这是预期结果，不要为用户本机开例外。来源确认：`log show --last 5m --style compact --predicate '(process == "syspolicyd" OR process == "CoreServicesUIAgent") AND eventMessage CONTAINS[c] "offstage"'`。隔离验收不要放到 `/Applications`，也不要从 Finder 打开。清理用 `brew uninstall --cask offstage`，别手动删残留。

## 正式打包与发布

在 Apple Silicon 的原生终端运行。钥匙串需要 `Developer ID Application` 证书和已配置的 `notarytool` profile。

```sh
export OFFSTAGE_SIGN_IDENTITY='Developer ID Application: NAME (TEAMID)'
export OFFSTAGE_NOTARY_PROFILE='offstage-release'
export OFFSTAGE_GITHUB_REPO='OWNER/offstage'
bash scripts/package-release.sh
```

1. 脚本从 `Resources/Info.plist` 读取版本，构建并签名 App 和 CLI，提交公证，装订后输出 ZIP、SHA-256 文件和 `offstage.rb`。
2. 在 `OFFSTAGE_GITHUB_REPO` 创建 `v0.1.0` Release，上传 `offstage-0.1.0-arm64.zip` 及其 `.sha256` 文件。首发说明见 [发布说明](../release/v0.1.0.md)。
3. 把生成的 `offstage.rb` 放入自有 tap `OWNER/homebrew-offstage` 的 `Casks/offstage.rb`。给用户的安装命令是 `brew install --cask OWNER/offstage/offstage`。
4. 在干净的 Apple Silicon 环境运行安装命令。打开 App 并授权，确认可正常启用虚拟屏。接着从 PATH 运行 `offstage status`、搬入测试窗口并截图取回。升级前从菜单正常退出，再运行 `brew upgrade --cask offstage`。

当前本机有 `Apple Development` 证书。正式包、公证和发布需要 Developer ID、钥匙串 profile 以及两个 GitHub 仓库地址。

## GitHub 仓库

源码已公开在 https://github.com/RunMintOn/offstage ，默认分支 `main`，推送用 `git push origin main`。

- 描述：A hidden second display for macOS agents: move a window onto it, preview, record, and hand it back.
- topics：`accessibility ai-agent cli computer-use desktop-automation macos menu-bar screen-capture-kit swift virtual-display`。设置命令是 `gh api -X PUT repos/RunMintOn/offstage/topics -f 'names[]=macos' …`，`names[]` 必须逐个 `-f` 传，不能逗号分隔。
- `gh repo view --json` 里 topics 字段叫 `repositoryTopics`，写成 `topics` 会报 unknown field。
- GitHub 的仓库社交预览图只能在网页设置里上传，API 不支持，别在脚本里找这个入口。
- 许可证是 [MIT](../LICENSE)，版权人写为 RunMintOn。第三方声明在 [THIRD_PARTY_NOTICES](../THIRD_PARTY_NOTICES.md)。
- 安装包不含 Skill。用户要手动把 `skills/offstage/SKILL.md` 复制到 Agent 的 skills 目录，步骤写在 [README](../README.md) 的「Agent Skill」小节。
- 尚未打 tag 或建 Release，等 Developer ID 签名和公证就绪后按上面流程做 `v0.1.0`。
