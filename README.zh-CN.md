<div align="center">
  <img src="docs/assets/offstage-icon.png" width="128" height="128" alt="">
  <h1>offstage</h1>
  <p><strong>给 Agent 一块虚拟屏，你照常用 Mac。</strong></p>
  <p>用 CLI 把指定窗口送到虚拟屏，随时预览、录屏或取回。</p>
  <p><a href="README.md">English</a> · 简体中文</p>
  <p>
    <a href="#安装">安装</a> ·
    <a href="#本机构建">本机构建</a> ·
    <a href="skills/offstage/SKILL.md">Agent Skill</a>
  </p>
</div>

## 安装

需要 Apple Silicon 和 macOS 15 或更新版本。给 Agent 配置 offstage 时，先安装 **App 和 CLI**，再安装 **offstage Skill**。

1. **安装 App 和 CLI。** 安装 [Homebrew](https://brew.sh/zh-cn/) 并确认 `brew` 已在 PATH 后，运行：

   ```sh
   brew install --cask RunMintOn/offstage/offstage
   ```

   这会安装 `offstage.app` 并把 `offstage` 命令加入 PATH。[预览版](https://github.com/RunMintOn/offstage/releases/tag/v0.1.0) 未经 Apple 公证。如果 macOS 拦截首次启动，尝试打开后到「系统设置 → 隐私与安全性 → 仍要打开」，按提示确认。详见 [Apple 的说明](https://support.apple.com/zh-cn/102445)。
2. **安装 Skill。** 把 [skills/offstage](skills/offstage/) 目录放进 Agent 会加载的 Skills 目录，目录里保留 `SKILL.md`。开启新会话让 Agent 读到它。
3. **打开 App 并授权。** 运行 CLI 前，先从「应用程序」打开 `offstage`。按提示授予辅助功能和屏幕录制权限，然后启用虚拟屏。运行 `offstage status`，确认 `active` 为 `true`。如果 macOS 仍拦截预览版，可以[从源码构建](#本机构建)。

Skill 可搭配能定位目标窗口的 Computer Use 工具完成点击和输入。

### 第一次搬窗

```sh
offstage status
offstage windows
offstage place --window ID
offstage screenshot --window ID -o /tmp/offstage.png
offstage release --window ID
```

把 `ID` 换成 `offstage windows` 返回的窗口 ID。手动把 App 放到 `~/Applications` 后，可以直接运行 `"$HOME/Applications/offstage.app/Contents/MacOS/offstage" status`。如果命令能运行但连不上宿主，先打开 App。完整命令列表见 `offstage --help`。

## 本机构建

需要 macOS 15 或更高版本及 Swift 6。克隆 `https://github.com/RunMintOn/offstage`，在仓库根目录运行以下命令。开发时可通过 `OFFSTAGE_SIGN_IDENTITY` 指定本机已有的签名身份。

```sh
app="$(bash scripts/build-app.sh)"
open "$app" --args --inactive --permissions
export PATH="$app/Contents/MacOS:$PATH"
offstage status
```

点击「权限与外观」面板里的授权按钮，按 macOS 的提示开启辅助功能和屏幕录制。系统要求重新打开 App 时，按系统提示操作。App 已运行时可通过 offstage 菜单的「权限与外观…」或 `offstage permissions` 打开面板。

首次正常打开 App 并完成授权后，点「启用 offstage」开始使用。用 `--inactive` 打开时可通过 `offstage enable` 启用。用 `offstage windows` 看窗口 ID，用 `offstage place --window ID` 搬入，用 `offstage screenshot -o /tmp/offstage.png` 截取虚拟屏，用 `offstage release --window ID` 取回。`offstage disable` 先取回受管理的窗口再停用虚拟屏。

悬停 offstage 菜单栏图标可看实时缩略图。想持续看画面，从菜单打开「悬浮预览」。可以拖住标题栏移动，关闭后再打开会回到上次位置。菜单里的「登录时启动」可以让 macOS 在下次登录时打开 offstage 并准备虚拟屏。

在「权限与外观…」可以切换细线或实心菜单栏图标，也可以让 App 和工作台跟随系统语言，或指定 English、简体中文。切换立即生效，CLI 固定使用英文。

在菜单栏的「虚拟屏位置」里可以选左上角、右上角、左下角或右下角，默认左上角。虚拟屏放在物理屏布局外侧，只在角点相接。可以选一个避开常用热角的位置。设置会保留，下次启用虚拟屏时生效。

## 将窗口交给 Agent

从菜单栏「送出当前窗口」，把已有内容的窗口交给 Agent。「取回窗口」会等待该窗口上已登记的操作结束，随后将窗口搬回物理屏。用完后，从「继续 Agent 操作」选回该窗口。Agent 会重新读取窗口状态后再操作。通过命令行可用 `offstage handoff take --window ID` 和 `offstage handoff resume --window ID` 做相同的交接。

Agent 停止后还卡在「等待取回」时，从「强制取回窗口…」选那个窗口。需要在使用 Agent 时切换物理屏桌面，可用 `offstage status` 的 `displaysHaveSeparateSpaces` 检查 macOS 设置。

需要连续使用物理屏时，先打开目标窗口再交给 Agent。本机实测 Computer Use 冷启动 Chrome 时，窗口会出现在物理屏并切到前台。已打开的 Chrome 搬入虚拟屏后，用户可在 TextEdit 打字，同时让 Agent 搜索。

## 录屏与关键步骤

可以从菜单栏开始、停止录屏，或用 `offstage record start` 和 `offstage record stop`。录屏采集虚拟屏画面，停止后 CLI 返回本机 MP4 路径。用 `offstage mark "保存后出现提示"` 留下截图和时间。录制期间的步骤会写入当前录屏记录，并带上视频时间。`offstage recordings` 列出最近的录屏及其步骤。

从菜单栏选「打开工作台」，查看虚拟屏实时画面和最近录屏。选一段录像，再点关键步骤，可以跳到对应时间并打开完整截图。`offstage workbench` 返回本机访问地址，适合脚本使用。

首次打开工作台后，offstage 会记住端口。重启 App 后，原标签页会自动重连。如果菜单提示端口被占用，再选一次「打开工作台」即可换用新地址。

## 开发时自用

[开发状态和下一步](docs/status.md)记录已经验证的行为、安装版更新方式和剩余任务。[实现要点与踩坑](docs/implementation-notes.md)记录系统 API 约束和包结构约定。

```sh
bash scripts/check-cli.sh
bash scripts/check-display.sh
bash scripts/dogfood.sh
bash scripts/check-workbench.sh
```

`check-cli.sh` 检查 CLI 与后台进程的连接，以及虚拟屏停用时的截图和录屏结果。`check-display.sh` 验证虚拟显示器可以加入和移除，期间物理显示器配置保持原样。`dogfood.sh` 打开两个测试窗口，验证只搬走指定窗口、截图包含预期画面，以及取回后回到原位。验证命令会打印产物目录。可设置 `OFFSTAGE_DOGFOOD_APP`，让桌面验证复用已授权的 App。

如果安装版正在运行且虚拟屏已启用，可用 `bash scripts/dogfood.sh --reuse-display` 直接验证搬窗和截图。现有虚拟屏会继续运行。这种方式下 CLI 来自源码构建，宿主和两项权限来自安装版，改完源码不用重装就能验 CLI 行为。

设置 `OFFSTAGE_DOGFOOD_HANDOFF=1` 验证交接。设置 `OFFSTAGE_DOGFOOD_RECORD=1` 验证网页实时预览、真实 MP4 和关键步骤跳转。支持用 `--crash-recovery` 在隔离实例测试进程异常退出和恢复。[真机验收步骤](docs/desktop-acceptance.md)包括 Chrome 并行输入、录屏、菜单栏和显示器生命周期。

`check-workbench.sh` 检查宿主重启后能否恢复工作台原地址，以及端口被占用时能否换用并保留新地址。它还用测试录像和无头 Chrome 验证回放、按步骤跳转和窄屏布局。它需要 `ffmpeg`，以及本机的 Playwright 或已安装的 `playwright-cli`。

使用 Computer Use 的 Agent 可加载 [offstage Skill](skills/offstage/SKILL.md)。

## 许可

[MIT](LICENSE)。虚拟显示器桥接层参考的 SpaceO 代码许可见 [第三方声明](THIRD_PARTY_NOTICES.md)。
