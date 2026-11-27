# v1 真机验收

使用完成授权的签名安装版及对应构建的 CLI。记录 macOS 版本、Computer Use 运行时版本以及每项验收的产物目录。安排可以短时使用桌面的时间。执行前发系统通知，至少等 3 秒再开始，结束时再发通知。

## 搬运、交接和回放

```sh
OFFSTAGE_DOGFOOD_HANDOFF=1 OFFSTAGE_DOGFOOD_RECORD=1 bash scripts/dogfood.sh --reuse-display
```

脚本保留同一应用两个测试窗口的状态、蓝色和绿色预览、关键步骤截图和录像对应帧。它会验证目标窗口取回前必须等登记操作结束，显式恢复后回到原虚拟屏。真实 AppKit 工作表打开时，新操作登记应返回 `window_blocked`，关闭后恢复。用截图和两个窗口的实际位置核对输出。

从「送出当前窗口」送出可编辑的测试窗口。让 Agent 登记一个操作，随后从菜单栏取回该窗口，观察等待状态。登记结束后编辑窗口里的测试内容，从菜单栏选「继续 Agent 操作」，确认 Agent 先读到修改后的值。关闭测试窗口或手动移回物理屏，确认下一次登记报告原因。

持续在物理屏输入时短暂悬停 offstage 图标，查看缩略图是否更新，同时观察输入和前台应用。离开图标或打开菜单后缩略图应消失。关闭虚拟屏后确认工作台显示停用。

从菜单打开「权限与外观…」，在「菜单栏图标」中切换细线与实心，确认右上角立即更新。重启 App 后确认仍使用所选图标，并能从图标重新打开面板。

## Chrome 与 Computer Use

先排除同名无界面实例，否则 `cua.getApp` 会报 `-10005: timeoutReached`。判定与清理命令见 [与 Computer Use 组合](computer-use-integration.md)。

1. 在可退出 Chrome 的时间开始。保存现有工作，在物理屏打开另一个 App 的空白文档。准备三段已知文本，分别覆盖 Chrome 启动、窗口搬运和搜索操作。
2. 在终端运行 `swift scripts/observe-desktop.swift > desktop.tsv`。记录各阶段时间。观察代码采样光标和前台应用，也记录 macOS 的前台应用切换通知。它不发送输入。
3. 从 Chrome 未运行开始，用 37 的 macOS `get_app_state` 启动 `com.google.Chrome`。测试人输入第一段文本，同时目视物理屏是否闪现 Chrome。运行 `offstage wait com.google.Chrome`，确认唯一目标窗口，保留 ID、PID、原位置。
4. 如果冷启动抢走前台，先记为冷启动失败，让测试人切回输入窗口，再继续测搬运和搜索。测试人输入第二段文本。用 `offstage place --window ID` 搬运并确认显示器。用已验证的窗口定向接口操作，或确保按 App 寻址的 Computer Use 只有那个目标窗口。搬入后先重读 CUA 状态。
5. 测试人输入第三段文本。按 [offstage Skill](../skills/offstage/SKILL.md)逐次登记 Computer Use 调用。Chrome 可用 `pressKey("super+l")`、`typeText("macOS ScreenCaptureKit")` 和 `pressKey("Return")`。等待结果页后，读取 AX 结果并保存虚拟屏截图。运行 `offstage release --window ID` 后确认窗口回到原位且保留结果。
6. 停止观察脚本。逐段对比实际文本，记录是否丢字、串到 Chrome、切换了前台或移动了光标。窗口闪现以现场观察为准，前台切换同时看日志。将启动、搬运、搜索三段分别记结果。

## 显示器和进程生命周期

- **进程异常退出。** 正常退出正在使用的 offstage 后，运行 `OFFSTAGE_DOGFOOD_APP="$HOME/Applications/offstage.app" bash scripts/dogfood.sh --crash-recovery`。脚本只强制退出它以独立控制目录启动的实例，记录重启前 macOS 对测试窗口的处理，再验证位置记录恢复原位和再次建屏。
- **登录自启。** 在安装版菜单开启「登录时启动」，核对 macOS 登录项状态。下次实际登录后记录 `offstage status`，确认宿主进程和虚拟屏已就绪。
- **分辨率。** 清空虚拟屏上的任务并停止录屏。执行 `swift scripts/check-resolution.swift "$(swift build --show-bin-path)/offstage"`。脚本用 Core Graphics 切换虚拟屏分辨率、截图并恢复原模式，核对物理屏状态。系统设置的「显示器」界面另需实际操作一次。
- **睡眠唤醒。** 睡眠前将宿主 PID、`offstage status`、显示器拓扑和 `sysctl kern.sleeptime kern.waketime` 输出保存在本机。操作者从苹果菜单睡眠，唤醒联网后再检查。对照两次状态和电源时间，确认确实发生了睡眠与唤醒，再测试截图与 `bash scripts/dogfood.sh --reuse-display`。
- **外接屏。** 拔插前后记录 `offstage status`、`offstage windows` 和 `system_profiler SPDisplaysDataType -json`，核对显示器拓扑。拔出原外接屏后取回从该屏送出的测试窗口，确认落在物理主屏可见区域。
- **光标跨边缘。** 在物理屏靠近虚拟屏的一边慢慢移动光标。记录进入虚拟屏、回到物理屏的实际行为和显示器排列，用结果确定默认摆位。
