# 发布 offstage 0.1.0

首发面向 Apple Silicon，App 声明最低版本为 macOS 15。当前已验证 macOS 15.7.9。ZIP 内只有一个 `offstage.app`，内附 `Contents/MacOS/offstage`。Homebrew cask 将 App 放到 `/Applications`，在 Homebrew 的 `bin` 创建 CLI 链接。

## 当前状态

[`v0.1.0` 预发布](https://github.com/RunMintOn/offstage/releases/tag/v0.1.0)提供 ad hoc 签名的 App ZIP。[公开 tap](https://github.com/RunMintOn/homebrew-offstage)提供 `brew install --cask RunMintOn/offstage/offstage`，首次启动指引见 [README](../README.zh-CN.md#安装)。Developer ID 和公证用于后续正式分发。

## 公开预览版

公开安装不依赖 Developer ID。Homebrew 只负责下载、校验和放置文件，Gatekeeper 在首次启动时拦截未公证的下载包，由用户在「系统设置 → 隐私与安全性 → 仍要打开」放行一次。用户明确要求先具备公开 `brew install`，因此预览版按此路径发布，公证留给后续正式分发。不要把「能安装」和「免拦截启动」当成同一个条件。

```sh
OFFSTAGE_GITHUB_REPO=RunMintOn/offstage bash scripts/package-release.sh --preview
```

脚本输出 `offstage-<版本>-arm64-preview.zip`、SHA-256 文件和 `offstage.rb`，cask 指向 GitHub Release 的 HTTPS 下载地址。把 ZIP 和校验文件上传到对应版本的预发布，再将生成的 cask 提交到 tap 的 `Casks/offstage.rb`。从干净的 Homebrew prefix 运行完整安装命令，确认 App、CLI 链接和卸载。

Homebrew 下载后给 App 及其内部每个 Mach-O 都写上 `com.apple.quarantine`，`spctl --assess` 对三者均返回 `rejected`。实测未先放行 App 时，直接运行 CLI 也会被拦：install 之后紧接着执行 `offstage --help` 得到 `Killed: 9`（退出码 137），并被 `syspolicyd` 记为 Gatekeeper 拒绝。验收顺序因此固定为：保留隔离标记，先打开 App 完成「仍要打开」和两项权限授权，再用干净 shell 检查 `offstage status` 与 `active: true`。

## tap 仓库独立的原因

Homebrew 按仓库命名约定解析三段式名字。`brew install --cask RunMintOn/offstage/offstage` 会自动添加 `RunMintOn/homebrew-offstage`，再从其中读取 `Casks/offstage.rb`。配方放在主仓库 `RunMintOn/offstage` 时，用户必须先 `brew tap RunMintOn/offstage https://github.com/RunMintOn/offstage.git` 再安装，多一步。第三方 macOS App 普遍采用独立 tap（如 AeroSpace、HashiCorp、Charmbracelet），offstage 沿用这一惯例。

`scripts/package-release.sh` 分三种模式：`--local` 用临时签名、cask 指向 `file://`，只用于本机验证；`--preview` 用 ad hoc 签名、cask 指向 GitHub Release；不带参数时要求 Developer ID 和公证 profile。

## 本地打包

```sh
bash scripts/package-release.sh --local
```

输出到 `.build/releases/`。`-local.zip` 使用临时签名，可在构建目录直接运行 `payload/offstage.app/Contents/MacOS/offstage --help`。生成的 cask 指向 ZIP 的绝对 `file://` 地址，复制配方到 tap 后，ZIP 留在原位。

## 本地 tap

不需要 GitHub Release。用本地 Git 仓库作为 tap，Homebrew 直接安装本地 ZIP。验收时可把以下命令中的 `brew` 换成隔离的 Homebrew，并用自己的 `--appdir`。Homebrew 7 已通过正常的 `tap`、`install` 和 `uninstall` 验证 App 安装与 CLI 链接。

```sh
release="$(bash scripts/package-release.sh --local)"
tap="$(mktemp -d "$PWD/.build/offstage-tap.XXXXXX")"
mkdir -p "$tap/Casks"
cp "$release/offstage.rb" "$tap/Casks/"
git -C "$tap" init
git -C "$tap" add Casks/offstage.rb
git -C "$tap" commit -m "Add local offstage cask"
brew tap offstage-local/offstage "$tap"
brew install --cask --appdir "$tap/apps" offstage-local/offstage/offstage
command -v offstage
brew uninstall --cask offstage
brew untap offstage-local/offstage
```

用 `-ef` 确认 `$(brew --prefix)/bin/offstage` 链接到本次安装的 App。Homebrew 会给包加隔离标记，临时签名的本地包在启动时会被 Gatekeeper 拦截。

Homebrew 7 的 trust 机制影响这条流程。非官方 tap 的 cask 默认不被加载。安装时把完整名字写出来（`brew install --cask <user>/<tap>/offstage`）或带 `--tap=` 会被当成一次显式允许，安装输出里出现 `==> Trusted cask`。要长期信任用 `brew trust --tap <user>/<tap>`。

用隔离 prefix 验收时，把 `$(brew --repository)` 克隆一份再执行其中的 `bin/brew`，并把 `Library/Homebrew/vendor/portable-ruby` 软链回真实路径，否则新 prefix 找不到 Ruby。`brew ruby` 下取不到调用方环境变量，参数只能走 `--` 之后的 `ARGV`。Homebrew 拒绝以系统临时目录为前缀，隔离 prefix 放在仓库 `.build/` 下。

## 正式打包与发布

在 Apple Silicon 的原生终端运行。钥匙串需要 `Developer ID Application` 证书和已配置的 `notarytool` profile。

```sh
export OFFSTAGE_SIGN_IDENTITY='Developer ID Application: NAME (TEAMID)'
export OFFSTAGE_NOTARY_PROFILE='offstage-release'
export OFFSTAGE_GITHUB_REPO='OWNER/offstage'
bash scripts/package-release.sh
```

1. 脚本从 `Resources/Info.plist` 读取版本，构建并签名 App 和 CLI，提交公证，装订后输出 ZIP、SHA-256 文件和 `offstage.rb`。
2. 用新版本发布已公证的 ZIP 及其 `.sha256` 文件，让预览版用户通过 `brew upgrade` 收到更新。
3. 用 `gh release upload` 覆盖同名资产（`--clobber`），把生成的 `offstage.rb` 提交到 `RunMintOn/homebrew-offstage` 的 `Casks/offstage.rb`。cask 版本号、SHA-256 与 ZIP 必须同源，三者缺一 `brew install` 就会校验失败。验收通过后更新两份 README 的首次启动步骤，删掉「仍要打开」的说明。
4. 在干净的 Apple Silicon 环境运行安装命令。打开 App 并授权，确认可正常启用虚拟屏。接着从 PATH 运行 `offstage status`、搬入测试窗口并截图取回。升级前从菜单正常退出，再运行 `brew upgrade --cask offstage`。

当前本机有 `Apple Development` 证书。正式包、公证和发布需要 Developer ID、钥匙串 profile 以及两个 GitHub 仓库地址。

## GitHub 仓库

源码已公开在 https://github.com/RunMintOn/offstage ，默认分支 `main`，推送用 `git push origin main`。

- 描述：A hidden second display for macOS agents: move a window onto it, preview, record, and hand it back.
- topics：`accessibility ai-agent cli computer-use desktop-automation macos menu-bar screen-capture-kit swift virtual-display`。设置命令是 `gh api -X PUT repos/RunMintOn/offstage/topics -f 'names[]=macos' …`，`names[]` 必须逐个 `-f` 传，不能逗号分隔。
- `gh repo view --json` 里 topics 字段叫 `repositoryTopics`，写成 `topics` 会报 unknown field。
- GitHub 的仓库社交预览图只能在网页设置里上传，API 不支持，别在脚本里找这个入口。
- 许可证是 [MIT](../LICENSE)，版权人写为 RunMintOn。第三方声明在 [THIRD_PARTY_NOTICES](../THIRD_PARTY_NOTICES.md)。
- Homebrew 安装 App 和 CLI。Agent 安装流程还需把 `skills/offstage/` 放入 Agent 加载的目录，步骤见 [README](../README.md)。
