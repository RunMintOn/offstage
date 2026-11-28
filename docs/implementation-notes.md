# 实现要点与踩坑

适用于 `Sources/OffstageHost`、`Sources/DisplayBridge`、`Sources/OffstageProtocol` 的维护者。环境为 macOS 15.7.9、Apple Silicon、Swift 6.2.4。改代码前先读 `.scratch/offstage-v1/spec.md` 的范围，再看 [当前开发状态](status.md)。

## 桌面空间模型

- offstage 在同一登录会话里加一块扩展显示器，默认放在物理屏布局的左上角。打开 macOS「显示器具有单独空间」时，两块屏可以各自切换 Space。搬运窗口只改坐标和尺寸，应用状态和登录态随同一个窗口保留。
- 在命令行探针中，先初始化 `NSApplication.shared`，再读 `NSScreen.screensHaveSeparateSpaces`。直接读取曾把本机已经生效的设置误报为关闭。
- 已开启「显示器具有单独空间」时，物理屏切换 Space 不影响 offstage 上的窗口。真机验证中，物理屏连续在桌面 3 至 7 间切换，Computer Use 对同一虚拟屏窗口的 17 次点击全部成功，窗口始终留在虚拟屏。验证记录见 [status](status.md)。
- 系统光标共用。offstage 不移动光标、不切换前台应用，但指针越过两屏接缝会进入虚拟屏。所以「用户可以继续工作」的边界是前台应用、键盘焦点和物理屏输入不受影响，不包括指针可能越界。角点摆位把接缝缩成一个点，见 [指针摆位](pointer-layout.md)。
- 判断「这块屏上发生了什么」要看 `displayID` 和画面，不要用前台应用推断。前台应用可以在物理屏，窗口却已经搬进虚拟屏。

## 权限与签名

- 分发包经网络下载后，`com.apple.quarantine` 会写入 App 包和包内每个 Mach-O，ad hoc 签名不足以放行，`spctl --assess --type execute` 返回 `rejected` 并附 AMFI `-423 "adhoc signed or signed by an unknown certificate chain"`。本机自建包不带该标记，所以开发版一直能跑。验证「用户能不能打开」必须用带隔离标记的下载包，不能用 `.build/` 里的产物。
- 隔离标记也会拦 CLI：用户尚未在图形界面放行时，直接执行已安装的 `offstage` 会被 `Killed: 9`（exit 137）。README 已固定为「先打开 App 授权，再运行 CLI」。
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

## 浮窗预览

- `MenuPreview` 里两个 `NSPanel` 共用一个 `PreviewPanel` 子类：常驻浮窗用 `.titled, .closable, .nonactivatingPanel` 并靠 `isMovableByWindowBackground` 拖标题栏；悬停缩略图仍是无边框、`ignoresMouseEvents`。两者共用同一条每 650ms 的截图任务。
- 不抢焦点要重写 `canBecomeKey`/`canBecomeMain` 返回 false。只设 `.nonactivatingPanel` 不够，默认 `NSPanel` 仍可能成为 key window。
- 跨 Space 可见：`collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]`，配合 `hidesOnDeactivate = false`。
- 位置存 `UserDefaults` 的 `floatingPreviewOrigin`，用 `NSStringFromPoint`/`NSPointFromString`。重开时按物理屏 `visibleFrame` 夹回，避免外接屏拔掉后落在屏外。判断所在屏用标题栏中点，浮窗跨屏边界时不会选错。
- AppKit 会把窗口原点对齐到设备半像素。测试先 `setFrameOrigin`，再读 `window.frame.origin` 作为断言基准，直接断言请求值会在 .5 处失败。
- 浮窗测试要运行真实 `NSApplication`，且只在显式开启时跑：`OFFSTAGE_TEST_FLOATING_PREVIEW=1 swift test`。它断言前台应用 PID 不变，所以被测试的菜单栏进程不能自己激活。

## 菜单栏图标与外观面板

- `MenuBarIcon` 用 `NSImage(size:flipped:true)` 的画布回调手绘 template 图像，`isTemplate = true` 交给系统适配浅色和深色菜单栏。状态项用 `NSStatusItem.squareLength`，图标模板仍是 18 pt 见方。
- 直接按 18 pt 画满会显得比旁边系统图标小。现做法是把图案整体放大 `1.12` 并居中：`context.translateBy(offset, offset)` 后 `scaleBy`。描边宽度要除以同一比例（`1.25 / artworkScale`），否则放大时线会跟着变粗。
- 判断「看起来小」用像素证据而不是目测。把图标画进 `CGContext`（2x），扫 alpha ≥128 的包围盒，得到实际图案尺寸。当前细线 28×26 px、实心 27×26 px，画布 36×36 px。改比例后复跑这个方法再定值。
- 样式选择存 `UserDefaults` 的 `menuBarIcon`，枚举 rawValue 即持久化值。切换走回调直接换 `statusItem.button.image`，不做重启提示。
- `PermissionPanel` 分为「系统权限」和「菜单栏图标」两块。每组是一个 `NSBox(boxType: .custom)` 圆角容器，行间用 `NSBox(boxType: .separator)`，组标题与组间距大于行内间距。面板构造时先 `refresh()` 一次，离屏渲染和打开显示都靠它填状态。
- 已授权时隐藏授权按钮、显示对勾，未授权时隐藏对勾。这样同一行只有一种操作，不会出现「已允许」这种伪按钮。
- 想在不打扰桌面的情况下看面板实际排版，用 AppKit 离屏渲染：构造窗口后不 `orderFront`，`contentView.cacheDisplay(in:to:)` 写 PNG，分别设 `NSAppearance(aqua)` 和 `.darkAqua` 各出一张。截图背景默认透明，要先在同一个 `NSGraphicsContext` 里铺 `NSColor.windowBackgroundColor`。这种临时快照适合一次性验收，不要留在测试里。

## 界面语言

- 分工是固定的：CLI（`--help`、`OffstageError.message`、CLI 侧提示）用英文，App 的菜单栏、权限与外观、悬浮预览与工作台共用一份 `UserDefaults` 的 `interfaceLanguage`，取值为 `system`、`english`、`simplifiedChinese`，默认 `system`。改语言只重建文案，不重启宿主，虚拟屏与工作台会话保持。
- `AppLanguage.tag()` 用 `Bundle.preferredLocalizations(from: ["en", "zh-Hans"], forPreferences:)` 解析系统语言，匹配不到回退 `en`。`ui(_:_:)` 每次调用都读 `UserDefaults`，所以菜单在 `menuNeedsUpdate` 里重建就会换语言，不需要缓存或通知。
- `OffstageError.message` 始终是英文，中文放在 `simplifiedChinese`。`CodingKeys` 只声明 `code` 和 `message`，JSON 与既有 CLI 断言不变。新增错误时两个文案都要给，漏掉中文则 App 侧显示英文。
- 非 `OffstageError` 的运行时错误没有译文，`uiMessage` 输出 `System error <domain> (<code>)`，不要拿 `localizedDescription` 冒充英文。
- `PermissionPanel` 切换语言时整块重建 `contentView`，重建前 `rows.removeAll()`；否则授权按钮的 tag 仍指向旧行，点击会操作错误权限。重建后把第一响应者交回语言下拉框。
- 工作台静态文案放在 `data-zh` 属性里，英文为默认文本；首次 `/api/state` 返回 `language`，切换时同时更新 `<html lang>`、`Intl.DateTimeFormat` 和动态串。重渲染保留已选录像和 `playback-status`，否则跳转提示会被下一次轮询清掉。
- 验收：`swift test` 覆盖面板即时切换与持久化；`scripts/check-workbench.mjs` 用 `page.route` 伪造改过 `language` 的 `/api/state` 模拟 App 内切换；`scripts/check-cli.sh` 断言错误 message 为英文。
- 未验证：macOS 系统语言实际切换后的表现（自动化只用语言选项验证），以及繁体中文与未支持语言的回退观感。

## Agent 就绪与交接

- `status.active` 由 `display` 推导，`Displays.info` 在 `creating` 期间返回 nil。否则建屏一开始就能读到 active，Agent 会立刻搬窗，而角点还没应用。
- `handoff begin` 在同一次响应里返回 `windows[0]`，即 `checkOperationTarget` 实际读到的 ID、PID、位置和 displayID。Agent 不必再查一次，核对与登记落在同一时刻。
- 强制取回只认当前凭证：`Handoffs.recover` 先比对 token，不符报 `operation_mismatch`；相符转 `waiting(nil)` 后走普通 `take`。取回失败保持 `waiting`，旧凭证已作废，迟到的 `handoff end` 会被拒。菜单先弹确认，因为点错窗口会把 Agent 正在操作的窗口抽走。
- `handoffRevision` 在 `resume` 后变化，SKILL 用它判断"上次以后发生过交接"，据此丢弃旧界面状态。

## 构建与发布

- `scripts/build-app.sh` 同时把 `offstage` 复制进 `Contents/MacOS`，Homebrew cask 的 `binary` 指向它。`OFFSTAGE_BUILD_CONFIGURATION=release` 切 release 构建，`OFFSTAGE_DISTRIBUTION=1` 追加 `--options runtime --timestamp`。先签内部 CLI 再签 bundle。
- 本机更新只用 `Apple Development` 身份。替换前必须比对 `codesign -d -r-` 的 designated requirement，一致才保住两项 TCC 授权。流程见 [status](status.md)。
- 本机安装版的 CLI 在 `~/Applications/offstage.app/Contents/MacOS/offstage`，不走 PATH 也能直接跑。
- App 图标按 Apple 的 macOS 图标网格出图：1024 画布、图案边长 824、四边留白 100、圆角 185.4。`swift scripts/build-app-icon.swift <原图> Resources/AppIcon-1024.png <iconset>` 先在原图上量出图案实心边界，只用 `824 ÷ 图案宽` 一个系数等比缩放，再用 824 圆角矩形蒙版把图案比正方高出的部分裁掉，朱红图案不参与任何非等比变换。之后 `iconutil -c icns` 打成 `Resources/AppIcon.icns`，由 `Info.plist` 的 `CFBundleIconFile` 引用、`build-app.sh` 复制到 `Contents/Resources`。母版 `Resources/AppIcon-1024.png` 入库，改图标从这里起步；`image_gen` 的 1254 px 原图只在 `~/.pi/agent/generated_images/` 下，属临时产物。
- 现用图标的旧版是整幅 `sips -Z 1024`，图案只占画布 77.1%，并排时比 80.5% 的邻居窄 4.5%，且图案比正方高 12 px、偏低。重排后成品 824×824、四边留白 100，朱红图案宽高比从 1.0181 变到 1.0209，属重采样阈值噪声。
- 网格数字的适用条件：1024 画布会在 App Store 上传时校验，824 图案与 185.4 圆角是 HIG 模板的几何建议，系统不做检查。并排观感只由图案占比决定，画布多大都不影响。判断方法是用 CGContext 把切片画进缓冲，扫 `alpha >= 128` 的包围盒，占比 = 图案边长 ÷ 画布边长。深色图标在浅底上看起来比同尺寸亮色小一圈，尺寸判断不能靠眼睛。
- 替换 icns 后需要 `killall Dock` 刷新启动台与 Dock 缓存，宿主进程不受影响。
- 预览 README 不必等 GitHub：`bun -e 'Bun.markdown.html(await Bun.file("README.md").text())'` 转 HTML，Playwright 拦截一个假域名把相对图片路径喂回去，再截图看首屏。

## Swift 与包结构

- `CGRect` 的 Codable 合成需要 `import CoreGraphics`，只 `import Foundation` 不够。
- `CGBitmapContext` 的缓冲第 0 行是图像顶部，CG 绘制坐标的原点在左下。用 `buf[y*w+x]` 量出来的行号不能直接当 CG y 使用，否则平移量的偏差等于中心差乘缩放系数（这次图标重排因此错了 16 px 两次）。两种可靠写法：按 `ah-(y+1)` 换算，或直接用 `translateBy` + `scaleBy` 让 CG 自己做映射。
- `#selector(complete)` 与 `NSResponder.complete(_:)` 重名会编译失败，回调方法要换名。
- SPM 资源 bundle（`offstage_OffstageHost.bundle`）不会自动进 `.app`。`scripts/build-app.sh` 用 `ditto` 复制到 `Contents/Resources`，`Workbench.asset` 用 `Bundle.module` 读取。
- 本地控制：`$TMPDIR` 或 `OFFSTAGE_RUNTIME_DIR` 下的 `control.sock`，目录权限 0700，`host.lock` 用 `flock` 保证单实例，`host.pid` 供脚本使用。
- 测试用 `OFFSTAGE_RUNTIME_DIR` 起隔离 host，不碰用户正在运行的实例；进程内不得无谓加锁或重复校验。

## 录屏与工作台

- `SCRecordingOutput` 需要 macOS 15+。顺序是 `addRecordingOutput` → `startCapture`，停止用 `stopCaptureWithCompletionHandler`。delegate 回调不在主线程，用 `Task { @MainActor }` 回主线程。
- 录制状态机在 `Recordings`：`starting → recording → finishing → saved`，异常走 `interrupted` 并写 `recording.json`，下次 `recent()` 会把残留的进行中记录标成 `interrupted`。
- 关键步骤 `offstage mark` 截一张虚拟屏 PNG，带 `videoOffset`（录制中）或仅时间（未录制）。
- 真机短录像的 `SCRecordingOutput.recordedDuration` 在录制中可能仍为 0。关键步骤从录制启动回调起用单调时钟计时。保存后读取 MP4 的实际时长，将超出媒体结束的时间限制到末尾附近。
- 网页服务首次打开时绑定 `127.0.0.1` 的系统分配端口，保存在 `LocalControl.directory` 下的 `workbench-port`。启动宿主时尝试恢复该端口，标签页按原地址轮询重连。遇到 `EADDRINUSE` 时，菜单显示提示，用户显式打开工作台才申请并保存新端口。`OFFSTAGE_RUNTIME_DIR` 让隔离实例拥有自己的端口记录。
- 网页服务校验 `Host` 头与 `Sec-Fetch-Site`，媒体支持 `Range` 供 `<video>` 拖动，响应带 CSP 和 `nosniff`。
- 实时预览用 `SCScreenshotManager` 单帧轮询（约 650ms），标签页隐藏时停；并发请求复用同一个 `Task`。
- 工作台验收用合成 MP4（ffmpeg 生成）+ 无头 Chrome。Playwright 库通过 `playwright-cli` 的真实入口 `createRequire` 复用，不额外装依赖。

## 与 Computer Use 组合

- `cua.getApp` 的 `-10005: timeoutReached` 可能来自同名 bundle ID 的无界面实例，而不是 offstage。offstage 按窗口 ID 和 PID 寻址，不受影响，因此会出现「offstage 搬窗截图正常、Computer Use 超时」。排查步骤见 [与 Computer Use 组合](computer-use-integration.md)。

## 未验证

以下是推断或尚未跑过的行为，不要当成已验证事实引用：

- 无打扰的冷启动方式。现用的 `cua.getApp` 已确认会让冷启动的 Chrome 抢前台。已打开的 Chrome 搬入后搜索与 TextEdit 并行打字已通过，详见 [与 Computer Use 组合](computer-use-integration.md)。
- 实体指针跨角点的行为（四角菜单选项已装机，尚未实际操作验收）、外接屏拔插，以及在系统设置界面调整虚拟屏分辨率。
- 浮窗的真实鼠标拖动、切换物理屏 Space 后的可见性、实时画面持续刷新。AppKit 测试只覆盖开关、位置恢复和前台焦点。
- 正式签名并公证的包在干净机器上的 Gatekeeper 放行与首次授权。
- 公开 Homebrew 预览版完成 Gatekeeper 放行后的 App、CLI 和权限流程。远端下载、quarantine 写入、CLI 被拦、安装、链接和卸载已验证，见 [开发状态](status.md)。
- 登录项实际登录仍待真机验收。菜单栏悬停、接手编辑后恢复、CLI 交接、工作表阻塞、真实录屏和隔离崩溃恢复已通过。
