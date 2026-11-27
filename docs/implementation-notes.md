# 实现要点与踩坑

适用于 `Sources/OffstageHost`、`Sources/DisplayBridge`、`Sources/OffstageProtocol` 的维护者。环境为 macOS 15.7.9、Apple Silicon、Swift 6.2.4。改代码前先读 `.scratch/offstage-v1/spec.md` 的范围，再看 [当前开发状态](status.md)。

## 桌面空间模型

- offstage 在同一登录会话里加一块扩展显示器，默认放在物理屏布局的左上角。打开 macOS「显示器具有单独空间」时，两块屏可以各自切换 Space。搬运窗口只改坐标和尺寸，应用状态和登录态随同一个窗口保留。
- 在命令行探针中，先初始化 `NSApplication.shared`，再读 `NSScreen.screensHaveSeparateSpaces`。直接读取曾把本机已经生效的设置误报为关闭。
- 已开启「显示器具有单独空间」时，物理屏切换 Space 不影响 offstage 上的窗口。真机验证中，物理屏连续在桌面 3 至 7 间切换，Computer Use 对同一虚拟屏窗口的 17 次点击全部成功，窗口始终留在虚拟屏。验证记录见 [status](status.md)。
- 系统光标共用。offstage 不移动光标、不切换前台应用，但指针越过两屏接缝会进入虚拟屏。所以「用户可以继续工作」的边界是前台应用、键盘焦点和物理屏输入不受影响，不包括指针可能越界。角点摆位把接缝缩成一个点，见 [指针摆位](pointer-layout.md)。
- 判断「这块屏上发生了什么」要看 `displayID` 和画面，不要用前台应用推断。前台应用可以在物理屏，窗口却已经搬进虚拟屏。

## 权限与签名

- TCC 记录绑定 signing requirement 和 code hash。ad-hoc 签名（`codesign -s -`）每次重编 hash 都变，辅助功能授权随即失效。固定做法：本机证书签名 + 固定安装路径 `~/Applications/offstage.app`，更新时用同一身份重签同一路径。`scripts/build-app.sh` 支持 `OFFSTAGE_APP_PATH` 和 `OFFSTAGE_SIGN_IDENTITY`。
- 权限状态必须在被授权的 App 进程内查询。宿主终端或独立 CLI 的 `AXIsProcessTrusted()` 结果不能代表它。
- `AXIsProcessTrustedWithOptions(kAXTrustedCheckOptionPrompt)` 在 Swift 6 下引用全局 var 报 concurrency 错误。请求逻辑封装在 ObjC 桥 `OffstageRequestAccessibility()`。
- `NSPanel.hidesOnDeactivate` 默认为 true。授权面板跳到系统设置后就消失，表现为「窗口时有时无、再点图标也不回来」。必须设 false，并在 `applicationShouldHandleReopen` 里重新 `show`。
- 授权面板先「授予」再「打开系统设置」两段式：同一按钮第二次点击改为跳转设置页，避免重复弹系统提示。

## CGVirtualDisplay

- 私有 API，类用 `NSClassFromString` 查，缺失时返回 nil 由上层报 `display_unavailable`。
- 显示器生命周期绑在持有对象上，进程退出即消失。所以常驻菜单栏进程持有，CLI 只通过 Unix socket 下指令。`--headless` 模式用于无桌面测试。
- device identity 固定（vendorID/productID/serialNum），避免每次新建身份在 WindowServer/ColorSync 留残留。
- 建屏后 `sleep 200ms` 等 WindowServer 发布，再核对拓扑：新屏 active 且不在 mirror set，其他物理屏的 bounds、pixels、mirror、main 全部不变。不满足就撤销并报 `display_topology`。
- 位置用 `CGBeginDisplayConfiguration` + `CGConfigureDisplayOrigin` 应用保存的角点。`DisplayCorner` 先找物理屏布局的最左或最右边，再从共用该边界的物理屏中选最上或最下的真实角点。菜单根据实际坐标显示生效情况。默认 1920×1080、60Hz、hiDPI 关闭。
- 左上角在真机上的结果是原点 `(-1920, -1080)`，即虚拟屏右下角与内建屏左上角相接。建屏后 `offstage status` 可能短暂报告 macOS 自动分配的原点，核对最终位置要轮询到它稳定。位置选择保存在 `UserDefaults` 的 `virtualDisplayCorner`，只在建屏时应用，避免任务进行中改变窗口坐标。
- 每次重建虚拟屏会分配新的 displayID（实测 14 → 17）。脚本和日志按 displayID 记录时要重新读取，不要缓存。
- `CGDisplayCopyAllDisplayModes` 公布的模式多于 `DisplayBridge` 里声明的三个：还能看到 640×480、800×600、1024×576、1024×768、1280×960、1344×756、1344×1008、1600×1200 等派生模式。运行中用 `CGDisplaySetDisplayMode` 切换后，宿主读到的新尺寸和 ScreenCaptureKit 截图尺寸都会跟着变。验证入口是 `scripts/check-resolution.swift`，改显示器相关代码后复跑。
- 建屏是唯一高风险动作（镜像、频限、身份残留）。`Displays.checkCooldown()` 限制 5 秒内重复建屏，重复 `enable` 直接复用现有屏。

## 窗口搬运

- AX 窗口与 CG 窗口 ID 的对应依赖未公开符号 `_AXUIElementGetWindow`（dlsym，见 `OffstageWindowID`）。没有它无法把 `AXUIElement` 和 `CGWindowList` 的条目对上。
- `CGWindowListCopyWindowInfo` 用 `.optionOnScreenOnly` 且只取 layer 0。搬进虚拟屏的窗口仍在列表里，`displayID` 可直接判断位置。
- 移动顺序：先设 `kAXSizeAttribute` 再设 `kAXPositionAttribute`。部分 App 只接受尺寸不接受位置，此时回滚并报 `window_position`。
- 搬运前把原 frame 和原 display 写入 `windows.json`，搬运后回读确认完全落在目标屏；失败则尝试移回并清理记录。
- 回读窗口属性时要区分 `AXError.noValue` 和调用失败。把 `.cannotComplete` 之类当成「窗口不存在」会掩盖真实原因。
- 取回时原显示器可能已拔掉：用 `Displays.containing()` 判断落点，回不到原位置就居中到主屏可见区域。虚拟屏被系统设成主屏时，`CGMainDisplayID()` 会指向虚拟屏，所以落点只能在物理屏里选。
- `AXUIElementSetAttributeValue` 成功且 AX 读到新位置后，`CGWindowListCopyWindowInfo` 仍可能短暂返回旧 frame。搬入和取回都观察到了这个时差。真机验收脚本等 WindowServer 报告预期位置再继续。
- 真机强制结束 offstage 后，窗口仍留在已消失的显示空间，CG 可见窗口和 AX 窗口列表一度都不返回它。重启先重建同一身份的虚拟屏，窗口重新可操作后再用位置记录恢复。若 CG 仍能按 ID 找到窗口且 PID 匹配，保留 AX 暂时读不到的窗口记录。
- 测试 fixture 的两个 `NSWindow` 默认会合并成 tab，`CGWindowList` 只看到一个窗口 id。`OffstageFixture` 设置 `tabbingMode = .disallowed`。这是搬窗验收第一次只找到一个窗口的原因。
- `Handoffs` 按窗口保存当前操作凭证、等待取回或已取回状态。结束操作时执行已排队的取回。用户继续后更新 `handoffRevision`，让 Skill 在很快完成的取回与继续之后仍能发现需要重读应用状态。

## Swift 与包结构

- `CGRect` 的 Codable 合成需要 `import CoreGraphics`，只 `import Foundation` 不够。
- `#selector(complete)` 与 `NSResponder.complete(_:)` 重名会编译失败，回调方法要换名。
- SPM 资源 bundle（`offstage_OffstageHost.bundle`）不会自动进 `.app`。`scripts/build-app.sh` 用 `ditto` 复制到 `Contents/Resources`，`Workbench.asset` 用 `Bundle.module` 读取。
- 本地控制：`$TMPDIR` 或 `OFFSTAGE_RUNTIME_DIR` 下的 `control.sock`，目录权限 0700，`host.lock` 用 `flock` 保证单实例，`host.pid` 供脚本使用。
- 测试用 `OFFSTAGE_RUNTIME_DIR` 起隔离 host，不碰用户正在运行的实例；进程内不得无谓加锁或重复校验。

## 录屏与工作台

- `SCRecordingOutput` 需要 macOS 15+。顺序是 `addRecordingOutput` → `startCapture`，停止用 `stopCaptureWithCompletionHandler`。delegate 回调不在主线程，用 `Task { @MainActor }` 回主线程。
- 录制状态机在 `Recordings`：`starting → recording → finishing → saved`，异常走 `interrupted` 并写 `recording.json`，下次 `recent()` 会把残留的进行中记录标成 `interrupted`。
- 关键步骤 `offstage mark` 截一张虚拟屏 PNG，带 `videoOffset`（录制中）或仅时间（未录制）。
- 真机短录像的 `SCRecordingOutput.recordedDuration` 在录制中可能仍为 0。关键步骤从录制启动回调起用单调时钟计时。保存后读取 MP4 的实际时长，将超出媒体结束的时间限制到末尾附近。
- 网页服务绑 `127.0.0.1` 随机端口，校验 `Host` 头与 `Sec-Fetch-Site`，媒体支持 `Range` 供 `<video>` 拖动，响应带 CSP 和 `nosniff`。
- 实时预览用 `SCScreenshotManager` 单帧轮询（约 650ms），标签页隐藏时停；并发请求复用同一个 `Task`。
- 工作台验收用合成 MP4（ffmpeg 生成）+ 无头 Chrome。Playwright 库通过 `playwright-cli` 的真实入口 `createRequire` 复用，不额外装依赖。

## 与 Computer Use 组合

- `cua.getApp` 的 `-10005: timeoutReached` 可能来自同名 bundle ID 的无界面实例，而不是 offstage。offstage 按窗口 ID 和 PID 寻址，不受影响，因此会出现「offstage 搬窗截图正常、Computer Use 超时」。排查步骤见 [与 Computer Use 组合](computer-use-integration.md)。

## 未验证

以下是推断或尚未跑过的行为，不要当成已验证事实引用：

- 无打扰的冷启动方式。现用的 `cua.getApp` 已确认会让冷启动的 Chrome 抢前台。已打开的 Chrome 搬入后搜索与 TextEdit 并行打字已通过，详见 [与 Computer Use 组合](computer-use-integration.md)。
- 实体指针跨角点的行为（四角菜单选项已装机，尚未实际操作验收）、外接屏拔插，以及在系统设置界面调整虚拟屏分辨率。
- 登录项实际登录仍待真机验收。菜单栏悬停、接手编辑后恢复、CLI 交接、工作表阻塞、真实录屏和隔离崩溃恢复已通过。
