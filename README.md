<div align="center">
  <img src="docs/assets/offstage-icon.png" width="128" height="128" alt="">
  <h1>offstage</h1>
  <p><strong>给 Agent 一块虚拟屏，你照常用 Mac。</strong></p>
  <p>用 CLI 把指定窗口送到虚拟屏，随时预览、录屏或取回。</p>
  <p>
    <a href="#安装">安装</a> ·
    <a href="#本机构建">本机构建</a> ·
    <a href="skills/offstage/SKILL.md">Agent Skill</a>
  </p>
</div>

## 安装

首发支持 Apple Silicon，要求 macOS 15 或更新版本。[发布指南](docs/release.md)记录 Homebrew tap 的准备进度。tap 发布后，一条 `brew install --cask OWNER/offstage/offstage` 会安装菜单栏 App 和 `offstage` 命令，`OWNER` 是 tap 的 GitHub 所有者。

打开 `offstage.app`，按面板提示授予辅助功能和屏幕录制权限，然后启用虚拟屏。运行 `offstage status` 检查状态。

### Agent Skill

安装包只包含 App 和 `offstage` 命令，Skill 不会自动安装。把仓库里的 `skills/offstage/SKILL.md` 复制到 Agent 读取 Skill 的目录，例如：

```sh
mkdir -p ~/.agents/skills/offstage
cp skills/offstage/SKILL.md ~/.agents/skills/offstage/

mkdir -p ~/.claude/skills/offstage
cp skills/offstage/SKILL.md ~/.claude/skills/offstage/
```

按你的 Agent 选择其中一个。规则是 `<你的 skills 目录>/offstage/SKILL.md`，放好后重新打开会话让 Agent 读到。Skill 依赖已安装的 App 和可用的命令行，缺一项时它会先让你打开 `offstage.app`。

## 本机构建

需要 macOS 15 或更高版本及 Swift 6。运行 `bash scripts/build-app.sh` 构建菜单栏 App。开发时可通过 `OFFSTAGE_SIGN_IDENTITY` 指定本机已有的签名身份。

```sh
app="$(bash scripts/build-app.sh)"
open "$app" --args --inactive --permissions
export PATH="$app/Contents/MacOS:$PATH"
offstage status
```

点击「权限与外观」面板里的授权按钮，按 macOS 的提示开启辅助功能和屏幕录制。系统要求重新打开 App 时，按系统提示操作。App 已运行时可通过 offstage 菜单的「权限与外观…」或 `offstage permissions` 打开面板。

首次正常打开 App 并完成授权后，点「启用 offstage」开始使用。用 `--inactive` 打开时可通过 `offstage enable` 启用。用 `offstage windows` 看窗口 ID，用 `offstage place --window ID` 搬入，用 `offstage screenshot -o /tmp/offstage.png` 截取虚拟屏，用 `offstage release --window ID` 取回。`offstage disable` 先取回受管理的窗口再停用虚拟屏。

悬停 offstage 菜单栏图标可看实时缩略图。想持续看画面，从菜单打开「悬浮预览」。可以拖住标题栏移动，关闭后再打开会回到上次位置。菜单里的「登录时启动」可以让 macOS 在下次登录时打开 offstage 并准备虚拟屏。

在「权限与外观…」的「菜单栏图标」中可以切换细线或实心幕缝。默认使用细线，切换立即生效并记住选择。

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
