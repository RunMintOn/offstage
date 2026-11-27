---
name: offstage
description: 使用 offstage CLI 把真实 Mac 应用的指定窗口送到虚拟屏，搭配现有 Computer Use 做测试，完成后取回窗口。
---

1. 运行 `offstage status`，确认辅助功能权限和虚拟屏状态。需要时运行 `offstage enable`。截图和录屏还需要屏幕录制权限。
2. 用现有 Computer Use 启动应用，再运行 `offstage wait APP` 获取候选窗口。按任务目标选择 ID，保留 `pid` 和 `displayID`。运行 `offstage place --window ID`，以返回的实际位置为准。用户已从菜单栏送入的目标可直接从 `offstage windows` 选取。
3. 每次使用 Computer Use 都要确认它的目标是该窗口。若接口只按 App 寻址，使用唯一且可确认的窗口。同一 App 有多个无法可靠区分的候选时，停下来说明原因。
4. 每次调用 Computer Use 前运行 `offstage handoff begin --window ID`，记住返回的 `operation`，并与上一次成功登记的 `handoffRevision` 比较。省略该字段表示还没有接手记录。如果上次以后发生过交接，丢弃旧界面状态，这次调用只读取当前状态。成功登记后调用一次 Computer Use。调用返回后，即使失败也运行 `offstage handoff end --window ID --operation TOKEN`。需要保留进度时，用 `offstage screenshot --window ID -o FILE` 或 `offstage mark "关键步骤"`。
5. 若返回 `handoff_paused`，或结束登记时的 `handoffs` 含 `waiting` 或 `taken`，检查 `offstage windows` 的当前交接状态。仍在等待或已取回时，暂停操作，说明状态并等用户从菜单栏选「继续 Agent 操作」。继续后用原 ID 和 PID 确认窗口回到虚拟屏，先登记并读取当前应用状态。窗口缺失、移出虚拟屏、阻塞或无法确认目标时，报告原因，附上最近一帧可用画面。
6. 正常完成后按用户需要运行 `offstage release --window ID`，用返回的实际落点确认取回结果。
