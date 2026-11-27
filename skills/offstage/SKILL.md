---
name: offstage
description: 使用 offstage CLI 把真实 Mac 应用的指定窗口送到虚拟屏，搭配现有 Computer Use 做测试，完成后取回窗口。
---

1. 运行 `offstage status`，检查虚拟屏和辅助功能权限。屏幕录制权限用于 offstage 截图。如果用户要在虚拟屏上工作且状态为停用，用 `offstage enable`。
2. 若应用尚未打开，用现有 Computer Use 获取该应用状态以启动它，然后运行 `offstage wait APP`。用返回的窗口 ID 确定目标。有多个候选时，明确选择其中一个。
3. 运行 `offstage place --window ID`，确认返回的窗口 ID 和显示器都符合预期。根据需要运行 `offstage screenshot --window ID -o FILE`。
4. 用现有 Computer Use 操作和读取目标应用。每次操作前确认 `offstage windows` 中的目标 ID 仍在虚拟屏上，并确认 Computer Use 当前针对的是同一个窗口。若使用的 Computer Use 接口只能按 App 寻址，且同一 App 有多个无法可靠区分的窗口，停止操作并说明原因。
5. 任务结束时按用户需要运行 `offstage release --window ID`，取回同一个窗口。记录目标窗口和实际结果。
