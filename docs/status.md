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
| `OFFSTAGE_DOGFOOD_RECORD=1 OFFSTAGE_DOGFOOD_HANDOFF=1 bash scripts/dogfood.sh --reuse-display` | 签名安装版真机通过。两个窗口的搬运和交接、实时预览蓝绿变化、MP4、关键步骤截图和实际视频帧均通过。产物在 `/tmp/offstage-dogfood.tLpWH1`。 |
| `OFFSTAGE_DOGFOOD_APP="$HOME/Applications/offstage.app" bash scripts/dogfood.sh --crash-recovery` | 隔离真机通过。直接结束宿主后，测试窗口暂时消失。重启后重建虚拟屏，同一窗口恢复到物理屏原位。产物在 `/tmp/offstage-dogfood.SktSIq`。 |
| `bash scripts/check-workbench.sh` | 通过。无头 Chrome 使用测试录像验证回放和关键步骤跳转，检查了宽屏与窄屏布局。也用打包后的 App 验证了资源加载。 |
| Chrome 与 Computer Use | 超时由三个遗留的无界面 Chrome 实例同名引起。全部结束后，同一 Pi 连接的 `cua.getApp("com.google.Chrome")` 从 `-10005: timeoutReached` 变为 2.2 秒返回窗口。排查方法见 [与 Computer Use 组合](computer-use-integration.md)。产物在 `/tmp/offstage-chrome-clean.sQeWFg`，更早的对照在 `/tmp/offstage-chrome.bKxtn1`。 |
| Chrome 窗口进虚拟屏 | 清理实例后，`offstage wait` 到唯一窗口（id 1135506, pid 42352），`offstage place` 搬到 displayID 14，`cua.getApp` 仍能读取该窗口，取回后回到 displayID 1。地址栏输入与搜索未执行。 |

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

1. **Chrome 搜索与并行打字。** 先按 [与 Computer Use 组合](computer-use-integration.md)确认没有同名无界面实例，再在虚拟屏的 Chrome 地址栏输入固定查询、提交并读结果。操作者在另一个 App 输入已知文本，记录丢字、串屏、前台切换和光标位置。地址栏元素索引在虚拟屏 Chrome 上尚未取得。
2. **菜单栏。** 按[真机验收步骤](desktop-acceptance.md)补验鼠标悬停时的前台输入、菜单栏接手编辑和恢复，及已知弹窗的阻塞提示。
3. **生命周期。** 补验实际登录、睡眠唤醒、外接屏拔插、分辨率切换及指针越界。登录和外接屏验收需要操作者配合。
