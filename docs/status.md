# 当前开发状态

[v1 规格](../.scratch/offstage-v1/spec.md)记录完整产品范围。[实现要点与踩坑](implementation-notes.md)记录系统 API 约束。[真机验收步骤](desktop-acceptance.md)记录复跑方式。[与 Computer Use 组合](computer-use-integration.md)记录 `-10005 timeoutReached` 的已知原因。源码已有虚拟屏、按 ID 搬窗和取回、权限面板、截图、录屏、关键步骤和本机网页工作台。已加入菜单栏悬停预览、可选登录自启，以及窗口取回时的等待、暂停和恢复。启动和操作 App 由现有 `37-cua-mcp` 提供，Agent 可加载 [offstage Skill](../skills/offstage/SKILL.md) 串起这些能力。

## 环境

macOS 15.7.9、Apple Silicon、Swift 6.2.4。Bundle ID `dev.offstage.mac`，安装位置 `~/Applications/offstage.app`，用钥匙串中的 `Apple Development` 证书固定签名。

## 验证记录

| 检查 | 结果 |
| --- | --- |
| `swift test` | 通过。验证登记中的操作阻止提前搬回、凭证只匹配登记操作、取回失败后仍暂停，以及显式恢复。 |
| `bash scripts/check-cli.sh` | 隔离运行通过。CLI 能访问后台进程，停用时截图、开始录屏和登记窗口操作返回明确错误。 |
| `bash scripts/check-display.sh` | macOS 15.7.9、Apple Silicon 真机通过。创建 1920×1080 扩展显示器，物理显示器配置保持原样，结束后虚拟屏移除。 |
| `bash scripts/dogfood.sh --reuse-display` | 使用已授权的安装版真机通过。测试创建两个窗口，只搬入指定窗口，命中预期截图内容，取回后验证窗口原位置。测试窗口已清理。 |
| `OFFSTAGE_DOGFOOD_RECORD=1 OFFSTAGE_DOGFOOD_HANDOFF=1 bash scripts/dogfood.sh --reuse-display` | 签名安装版真机通过。两个窗口的搬运和交接、实时预览蓝绿变化、MP4、关键步骤截图及实际视频帧均通过。真实 AppKit 工作表打开时，`handoff begin` 返回 `window_blocked`，关闭后恢复。产物在 `/tmp/offstage-dogfood.dIwaKl`。 |
| `OFFSTAGE_DOGFOOD_APP="$HOME/Applications/offstage.app" bash scripts/dogfood.sh --crash-recovery` | 隔离真机通过。直接结束宿主后，测试窗口暂时消失。重启后重建虚拟屏，同一窗口恢复到物理屏原位。产物在 `/tmp/offstage-dogfood.SktSIq`。 |
| `bash scripts/check-workbench.sh` | 通过。无头 Chrome 使用测试录像验证回放和关键步骤跳转，检查了宽屏与窄屏布局。也用打包后的 App 验证了资源加载。 |
| Chrome 与 Computer Use | 超时由三个遗留的无界面 Chrome 实例同名引起。全部结束后，同一 Pi 连接的 `cua.getApp("com.google.Chrome")` 从 `-10005: timeoutReached` 变为 2.2 秒返回窗口。排查方法见 [与 Computer Use 组合](computer-use-integration.md)。产物在 `/tmp/offstage-chrome-clean.sQeWFg`，更早的对照在 `/tmp/offstage-chrome.bKxtn1`。 |
| 虚拟屏 Chrome 搜索 | 在已打开的 Chrome 上通过。完整 AX 树包含地址栏。通过 `super+l`、`typeText`、`Return` 提交本地查询及 Google 搜索 `macOS ScreenCaptureKit`，读取 Apple Developer 文档结果。真实搜索的搬运和输入阶段未采样到前台切换，地址栏聚焦至读取结果期间未采样到光标移动。浏览器回到原新标签页并取回物理屏。产物在 `/tmp/offstage-v1-accept.7Knt14`。 |
| 虚拟屏分辨率切换 | `swift scripts/check-resolution.swift "$(swift build --show-bin-path)/offstage"` 使用签名安装版真机通过。同一虚拟屏从 1920×1080 切到 1280×720 后恢复。CLI 状态和两张 PNG 尺寸均正确，物理屏的分辨率、位置、主屏和镜像状态保持原样。 |

## 安装版与更新

`~/Applications/offstage.app` 已用原签名更新。辅助功能和屏幕录制授权在更新后保留。安装版已包含录屏、网页工作台、交接、悬停预览、登录项和崩溃恢复。

更新时先从菜单栏正常退出旧版，让它取回受管理的窗口并释放虚拟屏。在钥匙串选择与现有安装版相同的签名身份，再构建到同一位置。可以用 `codesign -d -r- "$HOME/Applications/offstage.app"` 查看现有签名要求，用 `security find-identity -v -p codesigning` 查找本机身份。

```sh
OFFSTAGE_APP_PATH="$HOME/Applications/offstage.app" \
OFFSTAGE_SIGN_IDENTITY="<与安装版相同的签名身份>" \
bash scripts/build-app.sh
```

打开安装版后，`offstage status` 可确认显示器和两项权限，`offstage workbench` 返回本机网页地址。构建和 CLI 用法见 [README](../README.md)。

## 接下来

1. **Chrome 冷启动与并行打字。** 排除同名无界面实例后，从未运行开始复测启动和搬运，重跑已通过的搜索操作。操作者在另一 App 输入已知文本，逐段核对丢字、串屏、前台切换和窗口闪现。
2. **菜单栏。** 从菜单栏送出、等待取回、编辑并恢复同一个窗口。悬停预览时持续打字，检查画面和焦点。
3. **生命周期。** 实际登录、睡眠唤醒、外接屏拔插、在系统设置改虚拟屏分辨率，从物理屏向右移动进入虚拟屏。现有日志已在虚拟屏坐标范围采样到指针，也采样到它回到物理屏。以上项目的操作顺序和判断标准见[真机验收步骤](desktop-acceptance.md)。
