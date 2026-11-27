# 当前开发状态

[v1 规格](../.scratch/offstage-v1/spec.md)记录完整产品范围，[实现要点与踩坑](implementation-notes.md)记录系统 API 约束、Swift/SPM 坑位和未验证项。当前已实现 Swift CLI 和菜单栏进程、虚拟显示器生命周期、按 ID 搬入和取回窗口、PNG 截图、授权面板、录屏与关键步骤，以及本机网页工作台。启动和操作 App 由现有 `37-cua-mcp` 提供，Agent 可加载 [offstage Skill](../skills/offstage/SKILL.md) 串起这些能力。

## 环境

macOS 15.7.9、Apple Silicon、Swift 6.2.4。Bundle ID `dev.offstage.mac`，安装位置 `~/Applications/offstage.app`，用钥匙串中的 `Apple Development` 证书固定签名。

## 验证记录

| 检查 | 结果 |
| --- | --- |
| `bash scripts/check-cli.sh` | 无桌面环境通过。CLI 能访问后台进程，停用时截图和开始录屏返回明确错误。 |
| `bash scripts/check-display.sh` | macOS 15.7.9、Apple Silicon 真机通过。创建 1920×1080 扩展显示器，物理显示器配置保持原样，结束后虚拟屏移除。 |
| `bash scripts/dogfood.sh --reuse-display` | 使用已授权的安装版真机通过。测试创建两个窗口，只搬入指定窗口，命中预期截图内容，取回后验证窗口原位置。测试窗口已清理。 |
| `bash scripts/check-workbench.sh` | 通过。无头 Chrome 使用测试录像验证回放和关键步骤跳转，检查了宽屏与窄屏布局。也用打包后的 App 验证了资源加载。 |

## 安装版与更新

当前安装在 `~/Applications/offstage.app`。本机已验证辅助功能和屏幕录制均已授权。安装版在授权面板修复后完成了真机搬窗验证。后续实现的录屏和网页工作台已进入源码及开发构建，尚未更新到该安装版。

更新时先从菜单栏正常退出旧版，让它取回受管理的窗口并释放虚拟屏。在钥匙串选择与现有安装版相同的签名身份，再构建到同一位置。可以用 `codesign -d -r- "$HOME/Applications/offstage.app"` 查看现有签名要求，用 `security find-identity -v -p codesigning` 查找本机身份。

```sh
OFFSTAGE_APP_PATH="$HOME/Applications/offstage.app" \
OFFSTAGE_SIGN_IDENTITY="<与安装版相同的签名身份>" \
bash scripts/build-app.sh
```

打开安装版后，`offstage status` 可确认显示器和两项权限，`offstage workbench` 返回本机网页地址。构建和 CLI 用法见 [README](../README.md)。

## 接下来

1. **真机采集和回放。** 更新并启用安装版，运行 `OFFSTAGE_DOGFOOD_RECORD=1 bash scripts/dogfood.sh --reuse-display`。检查 MP4 能打开、步骤跳转正确、网页实时画面仅来自虚拟屏。现有浏览器验收使用合成录像，真实屏幕采集和录屏尚未跑通验收。
2. **Chrome 与现有 Computer Use。** 按规格跑启动、搬窗、搜索、取回。在另一个 App 同时输入已知文本，记录短暂焦点变化、光标位置和两端文本。固化可复跑的组合验收。执行会打开窗口、发送点击和键盘输入的测试前，确认当时可以使用桌面，并发送开始和结束通知。
3. **窗口交接。** 完成窗口操作登记、取回等待与恢复。现在的 Skill 会检查指定窗口的位置，菜单栏可以送出当前窗口和取回指定窗口。Agent 暂停、等待接手和重读当前状态后继续还需要实现。
4. **补完 v1。** 实现菜单栏悬停实时缩略图和登录自启，补测崩溃后恢复、睡眠唤醒、外接屏拔插、分辨率切换及指针越界。
