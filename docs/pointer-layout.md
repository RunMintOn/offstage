# 防止光标滑进 offstage

本轮的问题是光标滑进不可见的扩展屏。验收保留同一个 Mac App 窗口的送出、操作和取回，同时检查物理屏上的正常移动、拖拽和输入。

## 选择角点

在菜单栏「虚拟屏位置」中选择物理屏布局的左上、右上、左下或右下角，默认左上角。选一个避开常用热角的位置，下次启用虚拟屏时应用。两个屏只在角点接触，WindowServer 继续处理原生键鼠输入。

多物理屏时，从布局最左或最右边的显示器选对应的外侧角点。macOS 调整了预期角点时，菜单显示实际位置。

实现在 `Sources/OffstageHost/DisplayCorner.swift`，纯几何、无系统调用。`Tests/OffstageHostTests/DisplayCornerTests.swift` 覆盖单屏四角和错位多屏选真实角点。改摆位先改 `.scratch/offstage-v1/spec.md` 的对应决定。

## 已验证与未验证

已验证：显示器可以只在角点接触且物理屏配置不变（原型，`kCGConfigureForAppOnly`）。安装版默认左上角，原点 `(-1920, -1080)`，两项权限保留。

未验证：从菜单选择其余三个角点后的实际位置；实体鼠标和触控板在角点附近的穿越频率；睡眠唤醒、外接屏拔插和重建后角点是否保持。沿用已有 `scripts/check-pointer-layout.swift` 做这些验收。

## 原型记录

在本机 macOS 15.7.9 上，用 `kCGConfigureForAppOnly` 请求把 offstage 移至远处。WindowServer 把它从 `(1728, 0)` 调整到 `(1728, 1117)`，只和内建屏右下角接触。内建屏位置和尺寸不变，探针退出后布局恢复。应用主动定位光标到 offstage 仍然成功。系统相对位移注入在物理屏内的对照也未使光标移动，因此这一轮没有验证鼠标或触控板经过角点的行为。

[Apple 文档](https://developer.apple.com/documentation/coregraphics/cgconfiguredisplayorigin(_:_:_:_:)) 说明显示器排列会消除空隙。[ActiveSpace 的记录](https://github.com/PerpetualBeta/ActiveSpace/commit/8bac603902eaaa23d04ea9328d679fd8218e2670) 报告过唤醒、锁屏和屏盖变化时光标越过角点。[SpaceO 的记录](https://github.com/ParthJadhav/SpaceO/blob/main/FINDINGS.md#41-stage--a-virtual-display-the-user-cannot-see) 则报告过调整坐标后的拆屏和重建故障。角点摆位的目标是减少误入，正式采用前应复测这些场景。

## 可复跑实验

先结束 offstage 上正在进行的任务。脚本复用已启用的虚拟屏，适用于内建屏与 offstage 各一块的布局。

```sh
swift scripts/check-pointer-layout.swift control 30
swift scripts/check-pointer-layout.swift top-left 30
swift scripts/check-pointer-layout.swift inspect
```

1. `control` 保留现有排列。旧版使用右侧接缝时，沿物理屏右边移动可作为对照。可以向左移动找回光标。
2. `top-left` 临时把虚拟屏放到左上角。用触控板和日常使用的鼠标快速、慢速、斜向推过角点，也试常用的热角和拖拽。可以用其余三个角对照，避开热角和程序坞。脚本输出位移样本、进入次数和停留样本。采样为零只说明本轮没有观察到穿越。
3. 实验退出后用 `inspect` 核对原布局。选定角点后，在实验期间用测试窗口验证截图、操作、取回，再验证睡眠唤醒及重建。外接屏场景还要验证物理屏之间的接缝可正常通过。

## 其他方案的代价

- **全局鼠标拦截或回拉。** 能保留现有窗口交接，但会进入物理鼠标的事件路径。回拉发生在越界之后，拖拽和系统的边缘行为都要实测。[Cursor Fence 的实测](https://github.com/razielpanic/cursor-fence/blob/HEAD/docs/INTERNALS.md) 记录了后台控制、光标抖动和合成事件越界。为解决日常误入，先用布局消除共享边，暂不引入这一层。
- **独立登录会话或虚拟机。** 登录会话有自己的桌面和指针，可以从根本上隔开物理桌面的边缘。现有窗口和实时应用状态无法原样交接，要在独立环境配置应用。等产品明确需要严格隔离时再考虑。
- **任务结束后停用。** 菜单里的「停用并取回窗口」今天就能用。虚拟屏移除后没有越界入口。任务仍在运行时，依旧需要解决摆位。
- **用布局消除共享边是当前选择。** 已否决在本次范围内引入全局鼠标拦截：它进入物理鼠标事件路径，需要额外验证拖拽、系统边缘行为和 Agent 合成点击。若角点在日常使用中仍频繁漏过，再按上一条的代价评估。
