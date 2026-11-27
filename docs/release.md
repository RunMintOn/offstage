# 发布 offstage 0.1.0

首发面向 Apple Silicon，App 声明最低版本为 macOS 15。当前已验证 macOS 15.7.9。ZIP 内只有一个 `offstage.app`，内附 `Contents/MacOS/offstage`。Homebrew cask 将 App 放到 `/Applications`，在 Homebrew 的 `bin` 创建 CLI 链接。

## 本地打包

```sh
bash scripts/package-release.sh --local
```

输出到 `.build/releases/`。`-local.zip` 使用临时签名，可在构建目录直接运行 `payload/offstage.app/Contents/MacOS/offstage --help`。生成的 cask 使用本地文件地址。已用 Homebrew 7 在隔离前缀验证安装 App、创建 CLI 链接和卸载。Homebrew 会给本地安装的文件加隔离标记，执行其中临时签名的二进制会触发 macOS「无法验证」弹窗。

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
