# 与 Computer Use（37-cua-mcp）组合

适用于用 `cua.getApp` / `get_app_state` 操作原生 App，并配合 offstage 把窗口送到虚拟屏的场景。环境为 macOS 15.7.9、LCU 0.15.0（CUA 26.1029.61003）。

## 指纹：`-10005: timeoutReached` 且应用明明有窗口

**现象**：`cua.getApp("com.google.Chrome")` 约 5 秒后返回 `Computer Use server error -10005: timeoutReached`。同一时刻：

- `cua.listApps()` 能列出该应用，`isRunning: true`。
- offstage 能列出、搬运、截图同一个 Chrome 窗口。
- 同一 Pi 连接上 `cua.getApp("com.apple.calculator")` 1 秒内正常返回 AX 树。

**已验证的触发条件**：多个进程同时属于 `com.google.Chrome`。无界面、临时 profile 的实例与日常 Chrome 同名。其中一个无界面实例还用普通激活策略（`NSApplicationActivationPolicyRegular`，`activationPolicy == 0`）登记。Computer Use 可能在按 bundle ID 解析目标时选到无窗口进程，具体选中哪个 PID 未观测。

本次发现三个无界面实例，已运行 4 小时到 24 天。进程工作目录分属三个项目，发起者和依赖方未确认。全部结束后，同一个 `getApp("com.google.Chrome")` 从超时变为 2.2 秒返回 `Window: "新标签页", App: Google Chrome`。

## 排查顺序

1. **拿对照**：在同一个 CUA 连接上试一个已打开、有窗口的 App（如 `com.apple.calculator`）。对照成功时，优先检查目标 App 的多个进程。
2. **数实例**：
   ```sh
   swift -e 'import AppKit; for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome") { print(app.processIdentifier, app.activationPolicy.rawValue) }'
   ```
   `activationPolicy` 0 是 `regular`，1 是 `accessory`，2 是 `prohibited`。同名实例里出现两个 `regular` 时，检查各 PID 的窗口和启动参数。
3. **看是不是无界面**和**谁在用它**：
   ```sh
   ps -p PID -o pid=,ppid=,etime=,command=        # 查找 --headless 与 --user-data-dir
   lsof -a -p PID -d cwd -Fn                      # 工作目录提供启动环境线索
   ```
4. **结束实例前确认全部条件**：可执行路径是 `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`、命令行含 `--headless`、不是用户日常浏览器。`kill -TERM` 即可。**结束别人的进程前要得到操作者许可**，并说明可能中断正在用它的自动化任务。
5. **复测**：`cua.getApp` 返回窗口标题与 AX 树。

## 适用条件与边界

- 判定依据是「按 bundle ID 解析的 App 目标」。offstage 与窗口操作按窗口 ID 和 PID 寻址，不受此问题影响，所以会出现「offstage 一切正常、Computer Use 超时」的组合现象。
- 同名的 `--headless` Chrome 来自 `playwright`/CDP 自动化很常见。Playwright 的 `chromium.launch({ channel: "chrome" })` 就是这种形态，本仓库的 `scripts/check-workbench.sh` 也会产生，脚本结束时正常关闭。
- 结束无界面实例是恢复手段，不是长期方案。长期方案要么让自动化使用独立浏览器（`chromium` 而非 `channel: "chrome"`），要么在操作前确认同名实例数量。
- 清理同名实例后，从 Chrome 完全退出状态调用 `cua.getApp` 可成功启动。在真机测试中，Chrome 先出现在物理屏并抢到 TextEdit 的前台。由 `NSWorkspace.didActivateApplicationNotification` 和现场截图交叉确认。测试记录在 [当前开发状态](status.md)。
- Chrome 已打开时，搬入后 `cua.getApp` 能返回完整 AX 树。在虚拟屏里用 `pressKey("super+l")`、`typeText` 和 `pressKey("Return")` 完成了本地查询和真实 Google 搜索。刚提交时 URL 可能已经变化，页面 AX 仍显示「新标签页」。等结果页标题与结果链接都出现再判定成功。
- 地址栏建议弹层可能在 `offstage windows` 短暂增加同 PID 的空标题窗口。用搬运前记录的 ID、PID、所在屏和 CUA 的标准窗口确认目标。如果发现第二个可操作的 Chrome 窗口，先确认 CUA 的寻址结果。
- 如果搬运前已读取 CUA 状态，搬运后立即发按键可能返回 `The user changed … Re-query the latest state with get_app_state`。搬入并确认窗口 ID、PID 和所在屏后，先重新 `getAXState` 再发键。一次真机复测已通过。
- 恢复 TextEdit 前台后，搬入已打开的 Chrome 并搜索，未记录前台切换。操作者确认 TextEdit 接收结果符合这次实际输入。

## 与其他记录的关系

- 这一条跨项目可复用，也适用于任何「按 bundle ID 解析原生 App」的工具。
- 本仓库同时存在 `.build/offstage.app` 和安装版时，两者共享 `dev.offstage.mac`。`cua.getApp("dev.offstage.mac")` 会报 Ambiguous 并列出两个路径，改用完整 App 路径调用。测试前先确认取到的是已授权的安装版。
- offstage 侧的取回、崩溃恢复、录屏坑位见 [实现要点与踩坑](implementation-notes.md)。
- 验收步骤与本次产物见 [当前开发状态](status.md)、[真机验收](desktop-acceptance.md)。
