# 与 Computer Use（37-cua-mcp）组合

适用于用 `cua.getApp` / `get_app_state` 操作原生 App，并配合 offstage 把窗口送到虚拟屏的场景。环境为 macOS 15.7.9、LCU 0.15.0（CUA 26.1029.61003）。

## 指纹：`-10005: timeoutReached` 且应用明明有窗口

**现象**：`cua.getApp("com.google.Chrome")` 约 5 秒后返回 `Computer Use server error -10005: timeoutReached`。同一时刻：

- `cua.listApps()` 能列出该应用，`isRunning: true`。
- offstage 能列出、搬运、截图同一个 Chrome 窗口。
- 同一 Pi 连接上 `cua.getApp("com.apple.calculator")` 1 秒内正常返回 AX 树。

**根因（本次已修复验证）**：macOS 按 bundle ID 归属应用，多个进程可以同时属于 `com.google.Chrome`。无界面、临时 profile 的实例（CI、Playwright、其他项目的自动化）与用户日常 Chrome 同名。其中一个无界面实例还用普通激活策略（`NSApplicationActivationPolicyRegular`，`activationPolicy == 0`）登记，看起来和有窗口的实例一样。Computer Use 按 bundle ID 解析目标时会选到没有可用窗口的进程。

本次遗留了三个无界面实例，来自其他项目的目录（`cwd` 分别指向 `web01-my-portfolio`、`xhs-slicer`、`36-md-editor`），已运行 4 小时到 24 天。全部结束后，同一个 `getApp("com.google.Chrome")` 从超时变为 2.2 秒返回 `Window: "新标签页", App: Google Chrome`。

## 排查顺序

1. **拿对照**：在同一个 CUA 连接上试一个肯定有窗口的 App（如 `com.apple.calculator`）。对照成功说明连接和原生服务正常，问题在目标 App 的多实例。
2. **数实例**：
   ```sh
   swift -e 'import AppKit; for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome") { print(app.processIdentifier, app.activationPolicy.rawValue) }'
   ```
   `activationPolicy` 0 是普通应用，1 不参与，2 是后台（`Accessory`）。同名实例里出现两个 0，就要怀疑。
3. **看是不是无界面**和**谁在用它**：
   ```sh
   ps -p PID -o pid=,ppid=,etime=,command=        # 查找 --headless 与 --user-data-dir
   lsof -a -p PID -d cwd -Fn                      # 工作目录揭示所属项目
   ```
4. **结束实例前确认全部条件**：可执行路径是 `/Applications/Google Chrome.app/Contents/MacOS/Google Chrome`、命令行含 `--headless`、不是用户日常浏览器。`kill -TERM` 即可。**结束别人的进程前要得到操作者许可**，并说明可能中断正在用它的自动化任务。
5. **复测**：`cua.getApp` 返回窗口标题与 AX 树。

## 适用条件与边界

- 判定依据是「按 bundle ID 解析的 App 目标」。offstage 与窗口操作按窗口 ID 和 PID 寻址，不受此问题影响，所以会出现「offstage 一切正常、Computer Use 超时」的组合现象。
- 同名的 `--headless` Chrome 来自 `playwright`/CDP 自动化很常见。Playwright 的 `chromium.launch({ channel: "chrome" })` 就是这种形态，本仓库的 `scripts/check-workbench.sh` 也会产生，脚本结束时正常关闭。
- 结束无界面实例是恢复手段，不是长期方案。长期方案要么让自动化使用独立浏览器（`chromium` 而非 `channel: "chrome"`），要么在操作前确认同名实例数量。
- 已观察：一次冷启动尝试期间 Chrome 成为前台（`NSWorkspace.didActivateApplicationNotification`）。是否每次都会闪现、能否避免，未验证。
- 未验证：清理实例后，Computer Use 在**虚拟屏上的** Chrome 里完成地址栏输入和搜索；`getAXState({disableDiffing: true})` 在虚拟屏 Chrome 上先只返回窗口标题行，是否随后返回完整树未知；并行打字是否会丢字。

## 与其他记录的关系

- 这一条跨项目可复用，也适用于任何「按 bundle ID 解析原生 App」的工具。
- offstage 侧的取回、崩溃恢复、录屏坑位见 [实现要点与踩坑](implementation-notes.md)。
- 验收步骤与本次产物见 [当前开发状态](status.md)、[真机验收](desktop-acceptance.md)。
