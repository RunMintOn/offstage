# 实现要点与踩坑

适用于 `Sources/OffstageHost`、`Sources/DisplayBridge`、`Sources/OffstageProtocol` 的维护者。环境为 macOS 15.7.9、Apple Silicon、Swift 6.2.4。改代码前先读 `.scratch/offstage-v1/spec.md` 的范围，再看 [当前开发状态](status.md)。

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
- 位置用 `CGBeginDisplayConfiguration` + `CGConfigureDisplayOrigin` 放到主屏 `maxX`。默认 1920×1080、60Hz、hiDPI 关闭。
- 建屏是唯一高风险动作（镜像、频限、身份残留）。`Displays.checkCooldown()` 限制 5 秒内重复建屏，重复 `enable` 直接复用现有屏。

## 窗口搬运

- AX 窗口与 CG 窗口 ID 的对应依赖未公开符号 `_AXUIElementGetWindow`（dlsym，见 `OffstageWindowID`）。没有它无法把 `AXUIElement` 和 `CGWindowList` 的条目对上。
- `CGWindowListCopyWindowInfo` 用 `.optionOnScreenOnly` 且只取 layer 0。搬进虚拟屏的窗口仍在列表里，`displayID` 可直接判断位置。
- 移动顺序：先设 `kAXSizeAttribute` 再设 `kAXPositionAttribute`。部分 App 只接受尺寸不接受位置，此时回滚并报 `window_position`。
- 搬运前把原 frame 和原 display 写入 `windows.json`，搬运后回读确认完全落在目标屏；失败则尝试移回并清理记录。
- 回读窗口属性时要区分 `AXError.noValue` 和调用失败。把 `.cannotComplete` 之类当成「窗口不存在」会掩盖真实原因。
- 取回时原显示器可能已拔掉：用 `Displays.containing()` 判断落点，回不到原位置就居中到主屏可见区域。
- 测试 fixture 的两个 `NSWindow` 默认会合并成 tab，`CGWindowList` 只看到一个窗口 id。`OffstageFixture` 设置 `tabbingMode = .disallowed`。这是搬窗验收第一次只找到一个窗口的原因。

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
- 网页服务绑 `127.0.0.1` 随机端口，校验 `Host` 头与 `Sec-Fetch-Site`，媒体支持 `Range` 供 `<video>` 拖动，响应带 CSP 和 `nosniff`。
- 实时预览用 `SCScreenshotManager` 单帧轮询（约 650ms），标签页隐藏时停；并发请求复用同一个 `Task`。
- 工作台验收用合成 MP4（ffmpeg 生成）+ 无头 Chrome。Playwright 库通过 `playwright-cli` 的真实入口 `createRequire` 复用，不额外装依赖。

## 未验证

以下是推断或尚未跑过的行为，不要当成已验证事实引用：

- 在真实虚拟屏上用 `SCRecordingOutput` 录制的 MP4，以及真机实时预览。目前只验证了合成素材与资源打包。
- Chrome 与 `37-cua-mcp` 的组合验收：冷启动是否闪现、操作时的焦点与光标、并行打字是否丢字。
- 指针跨越虚拟屏右边缘、睡眠唤醒、外接屏拔插、在系统设置改虚拟屏分辨率。
- 登录自启、崩溃后窗口恢复、窗口交接（Agent 暂停与恢复）均未实现。
