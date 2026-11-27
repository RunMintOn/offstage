# Agent 操作前确认就绪和窗口身份

Status: resolved

建屏经过 WindowServer 发布、位置设置和拓扑核对。状态应在这些步骤完成后再报告启用，避免 Agent 提前搬窗。`handoff begin` 随凭证返回实际核对的窗口，Agent 可以用它和原 ID、PID、目标显示器比对。找不到宿主时，错误提示打开已安装的 App。
