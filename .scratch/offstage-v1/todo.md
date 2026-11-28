# 首发改动清单

## 先完成应用改进

- [x] [可拖动的悬浮预览](issues/01-floating-preview.md)。保留悬停，浮窗配置为跨桌面可见。
- [x] [交接卡死后取回窗口](issues/02-stuck-handoff.md)。人工确认后仅处理受影响的窗口。
- [x] [Space 状态和窗口识别](issues/03-desktop-status.md)。CLI 提供设置状态，菜单补全窗口所属 App。
- [x] [Agent 操作前确认就绪和窗口身份](issues/05-agent-readiness.md)。状态反映建屏完成，登记响应返回现场确认的窗口。

## 再准备分发

- [x] [Homebrew 首发包准备](issues/04-homebrew-release.md)。一个 App 包含宿主和 CLI，隔离安装验证一个 cask 装卸两者。
- [x] 英文默认 README、简体中文版和 Agent 安装流程。App 与工作台共用语言设置，CLI 使用英文。
- [x] GitHub `v0.1.0` 公开预览版、远端 tap 和 README 安装入口。
- [ ] 在干净的 macOS 用户环境验收预览版首次启动、授权及 CLI，见 [开发状态](../../docs/status.md)。

## 后续试用

- 系统通知。优先观察用户漏掉的是可识别的阻塞，还是长时间等待取回，实际触发条件不同。
- 工作台状态。先补真实需求，例如展示正在操作的窗口。现有协议记录窗口和操作登记，没有任务名称或总体进度。
- 即时暂停。当前「取回」会阻止下一次登记，已发出的 Computer Use 调用由该工具执行。等遇到必须中断的场景，再评估调用方的取消支持。
