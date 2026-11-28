# 当前开发状态

[v1 规格](../.scratch/offstage-v1/spec.md)记录完整产品范围。[实现要点与踩坑](implementation-notes.md)记录系统 API 约束。[真机验收步骤](desktop-acceptance.md)记录复跑方式。[与 Computer Use 组合](computer-use-integration.md)记录 `-10005 timeoutReached` 的已知原因。源码已有虚拟屏、按 ID 搬窗和取回、权限面板、截图、录屏、关键步骤和本机网页工作台。菜单栏提供悬停与悬浮预览、登录自启，以及窗口交接与强制取回。启动和操作 App 由现有 `37-cua-mcp` 提供，Agent 可加载 [offstage Skill](../skills/offstage/SKILL.md) 串起这些能力。

[首发改动清单](../.scratch/offstage-v1/todo.md)记录应用改进与待完成的分发步骤。[发布指南](release.md)说明签名、公证和 Homebrew tap。

## 环境

macOS 15.7.9、Apple Silicon、Swift 6.2.4。Bundle ID `dev.offstage.mac`，安装位置 `~/Applications/offstage.app`，用钥匙串中的 `Apple Development` 证书固定签名。

## 验证记录

| 检查 | 结果 |
| --- | --- |
| `swift test` | 通过。验证单屏四个角点、错位多屏的外侧角点、窗口交接，以及权限与外观面板的菜单栏图标选项即时通知并保存。权限与外观面板用 AppKit 离屏查看浅色和深色。 |
| 菜单栏图标尺寸 | 用 CGContext 扫 alpha 包围盒，确认 18 pt 画布下图案为 28×26 px（细线）与 27×26 px（实心），@2x 约 13 pt，与相邻系统图标观感相当。放大比例和描边补偿见[实现要点](implementation-notes.md)。 |
| App 图标网格 | `swift scripts/build-app-icon.swift` 从 1254 px 原图重排，成品 1024 画布、图案 824×824、四边留白 100。朱红图案宽高比 1.0181 → 1.0209，离图案边距离按同一系数放大，无拉伸。旧版图案 790×799 只占画布 77.1%，Linekey 与 Wick 均为 80.5%，同屏对照像素宽 169 对 176。只用一个等比系数 0.8539，图案多出的 10 px 由 824 圆角蒙版从黑方块上下平边裁掉。安装版已用原签名替换，启动后回到 `.active`、两项权限保留、虚拟屏仍在 `(-1920, -1080)`。替换时 `offstage disable` 返回空 `windows` 数组，窗口实际已回到物理屏，用 `CGWindowListCopyWindowInfo` 核对 `X >= 0` 即可确认；换完 icns 用 `killall Dock` 刷新启动台缓存。 |
| `OFFSTAGE_TEST_FLOATING_PREVIEW=1 swift test` | 通过。AppKit 浮窗打开后保持原前台应用，关闭按钮和菜单开关走同一关闭流程，改变原生窗口位置后再打开能恢复坐标。此测试打开真实浮窗，用 AppKit 设置位置。实体鼠标拖动、切换 Space 和实时画面刷新仍待现场复核。强制取回覆盖迟到凭证与失败后重试。 |
| `OFFSTAGE_DOGFOOD_HANDOFF=1 bash scripts/dogfood.sh --reuse-display` | 更新后的签名安装版通过。操作登记同时返回经过实际位置核对的窗口 ID、PID 和虚拟屏 ID。正常交接、恢复和弹窗阻塞通过。产物在 `/tmp/offstage-dogfood.Hp0R77`。 |
| `bash scripts/package-release.sh --local` | 构建 Apple Silicon 本地 ZIP 和 cask。用隔离的 Homebrew 7 实际执行 `tap`、`install`、`uninstall`，核对新 shell 从 PATH 找到 CLI 且链接指向已装 App。临时签名的包用于安装验收。正式包待 Developer ID 签名和公证。 |
| `bash scripts/check-cli.sh` | 隔离运行通过。CLI 能访问后台进程，停用时截图、开始录屏和登记窗口操作返回明确错误。 |
| `bash scripts/check-display.sh` | macOS 15.7.9、Apple Silicon 真机通过。创建 1920×1080 扩展显示器，物理显示器配置保持原样，结束后虚拟屏移除。 |
| `bash scripts/dogfood.sh --reuse-display` | 使用已授权的安装版真机通过。测试创建两个窗口，只搬入指定窗口，命中预期截图内容，取回后验证窗口原位置。测试窗口已清理。 |
| `OFFSTAGE_DOGFOOD_RECORD=1 OFFSTAGE_DOGFOOD_HANDOFF=1 bash scripts/dogfood.sh --reuse-display` | 签名安装版真机通过。两个窗口的搬运和交接、实时预览蓝绿变化、MP4、关键步骤截图及实际视频帧均通过。真实 AppKit 工作表打开时，`handoff begin` 返回 `window_blocked`，关闭后恢复。产物在 `/tmp/offstage-dogfood.dIwaKl`。 |
| `OFFSTAGE_DOGFOOD_APP="$HOME/Applications/offstage.app" bash scripts/dogfood.sh --crash-recovery` | 隔离真机通过。直接结束宿主后，测试窗口暂时消失。重启后重建虚拟屏，同一窗口恢复到物理屏原位。产物在 `/tmp/offstage-dogfood.SktSIq`。 |
| `bash scripts/check-workbench.sh` | 通过。隔离宿主重启后，原地址无需再调用 CLI 即可访问。端口被占用时显式打开获得新地址，再重启仍保留。无头 Chrome 验证了回放、关键步骤跳转和窄屏布局。 |
| Chrome 与 Computer Use | 结束三个同名无界面 Chrome 实例后，同一 Pi 连接的 `cua.getApp("com.google.Chrome")` 从 `-10005: timeoutReached` 变为 2.2 秒返回窗口。排查方法见 [与 Computer Use 组合](computer-use-integration.md)。产物在 `/tmp/offstage-chrome-clean.sQeWFg`，更早的对照在 `/tmp/offstage-chrome.bKxtn1`。 |
| 虚拟屏 Chrome 搜索 | 在已打开的 Chrome 上通过。完整 AX 树包含地址栏。通过 `super+l`、`typeText`、`Return` 提交本地查询及 Google 搜索 `macOS ScreenCaptureKit`，读取 Apple Developer 文档结果。真实搜索的搬运和输入阶段未采样到前台切换，地址栏聚焦至读取结果期间未采样到光标移动。浏览器回到原新标签页并取回物理屏。产物在 `/tmp/offstage-v1-accept.7Knt14`。 |
| Chrome 冷启动 | 无同名实例时，`cua.getApp` 成功启动 Chrome，但 Chrome 窗口直接出现在物理屏上，并从 TextEdit 抢走前台。系统激活事件和现场截图都确认了这一点。日志见 `/tmp/offstage-live.jLvATD/desktop.tsv`。 |
| Chrome 与 TextEdit 同时操作 | 恢复 TextEdit 前台后，搬入和搜索期间未记录前台切换。虚拟屏 Chrome 返回 Apple Developer 搜索结果，取回后窗口回到原位。操作者看过 TextEdit 截图后确认接收内容符合当时的实际输入。产物在 `/tmp/offstage-live.jLvATD`。 |
| 菜单栏悬停、取回和继续 | 操作者确认悬停时看到虚拟屏画面，TextEdit 继续接收输入。同一个 TextEdit 窗口从菜单送出，操作登记期间取回进入 `waiting` 并留在虚拟屏，结束登记后回到物理屏。操作者追加「接手成功」，从菜单继续。Agent 按新 `handoffRevision` 截图，读到修改后的内容。窗口最后归还原位，产物在 `/tmp/offstage-live.jLvATD`。 |
| 虚拟屏分辨率切换 | `swift scripts/check-resolution.swift "$(swift build --show-bin-path)/offstage"` 使用签名安装版真机通过。同一虚拟屏从 1920×1080 切到 1280×720 后恢复。CLI 状态和两张 PNG 尺寸均正确，物理屏的分辨率、位置、主屏和镜像状态保持原样。 |
| 睡眠唤醒 | 从苹果菜单睡眠约 9 秒，再通过触控板或键盘从 Deep Idle 唤醒。宿主 PID 和显示器拓扑保持原样，虚拟屏为 1920×1080，两项权限正常。唤醒后全屏截图成功，测试窗口可搬入、截图并取回原位。产物在 `/tmp/offstage-wake.zByufq` 和 `/tmp/offstage-dogfood.v1mC9K`。 |
| 物理屏切换 Space 时继续操作 | 签名安装版真机通过，已开启「显示器具有单独空间」，offstage 位于内建屏右侧。操作者从桌面 3 切到 4，停留约 18 秒后切回，随后在桌面 3 至 7 间快速切换。日志中 offstage 始终留在自己的 Space。预检点击后，Computer Use 连续 17 次点击同一测试窗口，每次登记操作并截图核对，计数从 1 逐次递增到 18。窗口最终按同一 ID 取回原位。产物在 `/tmp/offstage-spaces-probe/run`。 |
| 安装版默认角点 | 用原签名替换并启动安装版。虚拟屏为 1920×1080，原点 `(-1920, -1080)`，只在左上角接触内建屏。物理屏配置和两项权限保持原样。 |
| 中英文语言设置 | AppKit 离屏测试验证权限与外观面板即时切换并保存。无头 Chrome 验证已经打开的工作台切换语言时保留选中的录屏与回放位置。CLI 隔离测试核对兼容的 JSON 错误结构和英文提示。开发版以原签名更新后恢复 active，两项权限通过，虚拟屏为 1920×1080、原点 `(-1920, -1080)`。 |
| 本地 Homebrew tap | 隔离 Homebrew 7 用 `brew tap <本地仓库>` 后安装 cask，CLI 链接指向 App 内二进制，`command -v offstage` 在干净 `zsh -f` 下命中，卸载后链接清除。安装时点名 `/offstage` 触发 Homebrew 7 的显式信任。临时签名包被 Gatekeeper 拦，属预期。 |
| 公开 Homebrew tap | 干净的隔离 Homebrew 7 用 `brew install --cask RunMintOn/offstage/offstage` 自动添加远端 tap，下载并校验 GitHub Release ZIP。App 安装、CLI 链接、干净 shell 的命令发现及卸载均通过。未先打开 App 时，Gatekeeper 也会拦截 CLI。系统放行后能否启动 CLI 并启用虚拟屏待现场验收。 |

## 安装版与更新

`~/Applications/offstage.app` 已用原签名更新。辅助功能和屏幕录制授权在更新后保留。安装版已包含朱红侧光 App 图标、新版「权限与外观」面板、细线与实心菜单栏图标、四角位置选项、录屏、网页工作台、交接和强制取回、悬停和悬浮预览、登录项、崩溃恢复及内置 CLI。工作台已写入端口记录，更新后核对了工作台接口读到的虚拟屏 ID 与 CLI 一致。

更新分两步。先构建到临时路径并与安装版比对签名要求，一致后再停用、退出、替换、启动和核对。

```sh
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
staged="$(mktemp -d "$PWD/.build/offstage-install.XXXXXX")/offstage.app"
OFFSTAGE_APP_PATH="$staged" OFFSTAGE_SIGN_IDENTITY="$identity" bash scripts/build-app.sh
codesign --verify --strict "$staged"
diff <(codesign -d -r- "$HOME/Applications/offstage.app" 2>&1 | grep '^designated') \
     <(codesign -d -r- "$staged" 2>&1 | grep '^designated')
```

替换前用 `offstage status` 确认无录屏、`offstage windows` 确认没有受管理窗口或交接。用 `offstage disable` 取回窗口，再 `kill -TERM <宿主 PID>`，等进程退出后替换目录并 `open -g`。旧版目录先移到临时路径，核对失败时移回。

核对通过条件是 `offstage status` 显示 `.active`、两项权限为 true，且 `.display.frame[0]` 等于所选角点。物理屏的 bounds、像素、主屏和镜像状态应与替换前一致。

- 刚启动时 `status` 可能仍报告 macOS 自动分配的原点 `(1728, 0)`，等 1 到 2 秒再读。曾因只查一次 `.active` 就判定成功，角点不符而触发回滚。
- 宿主 PID 读 `~/Library/Application Support/offstage/run/host.pid`，再用 `ps -ww -p "$pid" -o comm=` 核对可执行文件完整路径。带 `--inactive` 参数运行时，`pgrep -fx <完整路径>` 匹配不到。
- 旧目录用 `trash` 删除，保留到核对通过为止。

重新打开安装版后，用 `offstage status` 确认显示器最终位置和两项权限。建屏初期可能先读到 macOS 自动分配的位置。`offstage workbench` 返回本机网页地址。构建和 CLI 用法见 [README](../README.md)。

## 接下来

- **Homebrew 预览版首次启动验收。** `v0.1.0` 已通过 `RunMintOn/homebrew-offstage` 分发，安装步骤见 [README](../README.zh-CN.md#安装)。在干净的 macOS 用户环境复核 Gatekeeper「仍要打开」、两项权限和启用虚拟屏。[发布指南](release.md)记录打包与隔离 prefix 验收。

- **悬浮预览的现场复核。** 拖动、切换物理屏 Space 和持续刷新只经 AppKit 测试，实体鼠标操作待试用。
- **光标误入虚拟屏。** 安装版已加入[菜单栏的四角位置选项](pointer-layout.md)，默认左上角，下次启用时生效。菜单切换和实体指针的跨角行为待日常试用。
- **冷启动。** 组合流程当前应使用已打开的目标窗口。要把冷启动也做到无打扰，需要另行验证 Chrome 的启动方式。
- **生命周期。** 实际登录、外接屏拔插，以及在系统设置改虚拟屏分辨率。操作顺序和判断标准见[真机验收步骤](desktop-acceptance.md)。
