# 20260421_103738_stage3_touchpad_input_driver

## 记录范围

- 本文件如实记录刚刚完成的“触控板策略化改造”阶段三源码修改，以及对应的验证结果。
- 文件名前缀时间戳 `20260421_103738` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 阶段三开始前，工作区为空；因此下面记录的 `git diff` / `git status` / 当前源码 changes，可以直接视为本轮阶段三本身的源码增量。
- 记录内容参考了本轮阶段三开始前的 `git status --short`、当前 `git status --short`、本轮相关路径的 `git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `3` 个文件：
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift`
  - 新增未跟踪：`GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift`
- 在生成本记录前，本轮没有修改任何既有 `.md` 文件，也没有提交代码；本记录文件本身由当前指令新增到 `commit_records`。

## 当前改动概览

```bash
# 文件路径: 项目根目录（阶段三实施前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 确认阶段三开工前工作树为空，因此当前源码 changes 可以直接视为本轮阶段三的真实增量。
# [无输出]
```

```bash
# 文件路径: 项目根目录（记录文件时间戳）
# 函数/命令: date +"%Y%m%d_%H%M%S"
# 功能说明: 获取本记录文件名与标题使用的实际时间戳。
20260421_103738
```

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录本轮“touchpad 输入 driver”修改在生成 markdown 记录前的真实工作树状态；当前共有 2 个已跟踪源码文件修改，外加 1 个新增源码文件。
 M GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift
```

```bash
# 文件路径: 项目根目录（本轮源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift" "GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift" "GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift"
# 功能说明: 统计本轮已跟踪源码文件的差异规模；这里不会把 1 个新增未跟踪文件计入 diff stat，所以需要结合 git status 一起理解实际改动面。
 .../SliderVirtualControlsDriver.swift              | 12 +-------
 .../InputSemantics/VirtualControlsSystem.swift     | 33 ++++++++++++++++++----
 2 files changed, 28 insertions(+), 17 deletions(-)
```

从当前 changes 看，阶段三落下的是“真实的 touchpad 输入语义”，不是渲染：

1. `VirtualControlsSystem` 新增 touchpad 行程配置，并把 `.touchpad` 从 fallback 切换为正式 driver。
2. 新增 `TouchpadVirtualControlsDriver`，按“相对位移”输出 `steering` / `throttle`，并沿用消费 `touch id` 的输入过滤语义。
3. `SliderVirtualControlsDriver` 改为复用共享的 steering dead-zone 归一化逻辑，避免 slider / touchpad 两套手感各自分叉。
4. 当前 touchpad 模式的 `presentation` 仍返回 `.hidden`，这是阶段三的刻意边界，渲染会在阶段四补齐。

## 1. `VirtualControlsSystem.swift`：把 `.touchpad` 从 fallback 变成正式 driver

修改前，`VirtualControlsSystem` 只知道 `inputMode` 是 `.touchpad`，但并没有真实 touchpad 实现；系统会记一条 fallback 日志，然后继续使用 `SliderVirtualControlsDriver`。同时，steering dead-zone 的归一化逻辑只散落在各 driver 自己的私有方法里，还没有共享入口。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: Configuration / makeInputDriver(for:)
// 修改前功能: 只有基础模式配置；当请求 .touchpad 时仍记录 fallback 日志并继续返回 SliderVirtualControlsDriver。
struct Configuration {
    var handedness: VirtualControlsHandedness = .leftMovementRightActions
    var steeringDeadZoneRatio: CGFloat = 0.12
    var inputMode: VirtualControlsInputMode = .sliders
}

private static func makeInputDriver(for mode: VirtualControlsInputMode) -> any VirtualControlsInputDriver {
    switch mode {
    case .sliders:
        return SliderVirtualControlsDriver()
    case .touchpad:
        NSLog(
            "[VirtualControlsSystem] kind=inputModeFallback requested=%@ fallback=%@",
            mode.rawValue,
            VirtualControlsInputMode.sliders.rawValue
        )
        return SliderVirtualControlsDriver()
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: Configuration / makeInputDriver(for:) / adjustedSteeringValue(_:)
// 修改后功能: 为 touchpad 新增行程配置，.touchpad 直接返回正式 driver，并把 steering dead-zone 归一化提升为共享配置方法。
struct Configuration {
    struct TouchpadConfiguration {
        var steeringTravelWidthRatio: CGFloat = 0.3
        var throttleTravelHeightRatio: CGFloat = 0.55
        var minimumSteeringTravel: CGFloat = 72
        var maximumSteeringTravel: CGFloat = 220
        var minimumThrottleTravel: CGFloat = 96
        var maximumThrottleTravel: CGFloat = 260
    }

    var handedness: VirtualControlsHandedness = .leftMovementRightActions
    var steeringDeadZoneRatio: CGFloat = 0.12
    var inputMode: VirtualControlsInputMode = .sliders
    var touchpad = TouchpadConfiguration()
}

private static func makeInputDriver(for mode: VirtualControlsInputMode) -> any VirtualControlsInputDriver {
    switch mode {
    case .sliders:
        return SliderVirtualControlsDriver()
    case .touchpad:
        return TouchpadVirtualControlsDriver()
    }
}

extension VirtualControlsSystem.Configuration {
    func adjustedSteeringValue(_ rawValue: CGFloat) -> CGFloat {
        let magnitude = abs(rawValue)
        guard magnitude > steeringDeadZoneRatio else {
            return 0
        }

        let scaledMagnitude = min(
            (magnitude - steeringDeadZoneRatio)
                / max(1 - steeringDeadZoneRatio, 0.001),
            1
        )
        return rawValue.sign == .minus ? -scaledMagnitude : scaledMagnitude
    }
}
```

这一步的真实变化有三点：

1. `.touchpad` 不再是假开关，而是有了独立驱动入口。
2. touchpad 的水平/竖直行程被配置化，后续要调手感不必进 driver 改硬编码。
3. steering dead-zone 的归一化被提升为共享逻辑，后续不同输入模式可以复用同一套方向响应曲线。

## 2. 新增 `TouchpadVirtualControlsDriver.swift`：以相对位移驱动 `steering` / `throttle`

阶段三之前，这个文件不存在，`touchpad` 也没有真正的输入实现。

新增前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift
// 函数/作用域: 文件级
// 修改前功能: 文件不存在；touchpad 模式没有独立 driver，仍由 VirtualControlsSystem fallback 到 SliderVirtualControlsDriver。
// 新增前无源码。
```

新增后，driver 的主干流程是：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift
// 函数/作用域: processFrame(...) / captureTouchIfNeeded(...)
// 修改后功能: 只在 virtualControls 视口有效区域内捕获单指，记录 anchorPoint，并把本帧 steering / throttle 结果写回 VirtualControlsState，同时继续消费 touch id。
@MainActor
final class TouchpadVirtualControlsDriver: VirtualControlsInputDriver {
    let mode: VirtualControlsInputMode = .touchpad

    private var gestureState = TouchpadGestureState()

    func processFrame(
        inputFrame: InputFrame,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        configuration: VirtualControlsSystem.Configuration
    ) -> VirtualControlsFrameResult? {
        guard let controlBounds = ViewportLayoutGeometry.effectiveLayoutBounds(
            for: .virtualControls,
            in: viewportLayout,
            presentation: presentation
        ),
        controlBounds.width > 0,
        controlBounds.height > 0 else {
            return nil
        }

        let previousTouchID = gestureState.touchID
        var consumedTouchIDs: Set<Int> = []

        captureTouchIfNeeded(
            from: inputFrame.touchesBeganThisFrame,
            within: controlBounds,
            consumedTouchIDs: &consumedTouchIDs
        )

        var currentTouchID = gestureState.touchID
        var state = VirtualControlsState.idle(mode: mode)
        var steeringState = state.axisState(for: .steering)
        var throttleState = state.axisState(for: .throttle)

        if let trackedTouchID = currentTouchID {
            if let activeTouch = activeTouch(in: inputFrame, id: trackedTouchID) {
                consumedTouchIDs.insert(trackedTouchID)
                gestureState.update(with: activeTouch)

                let controlValues = resolvedControlValues(
                    for: gestureState,
                    bounds: controlBounds,
                    configuration: configuration
                )
                steeringState.value = controlValues.steering
                steeringState.isActive = true
                throttleState.value = controlValues.throttle
                throttleState.isActive = true
            } else {
                if frameContainsTouchTermination(inputFrame, id: trackedTouchID) {
                    consumedTouchIDs.insert(trackedTouchID)
                }
                gestureState.clear()
                currentTouchID = nil
            }
        }

        let pressedThisFrame = previousTouchID == nil && currentTouchID != nil
        let releasedThisFrame = previousTouchID != nil && currentTouchID == nil

        steeringState.pressedThisFrame = pressedThisFrame
        steeringState.releasedThisFrame = releasedThisFrame
        throttleState.pressedThisFrame = pressedThisFrame
        throttleState.releasedThisFrame = releasedThisFrame

        state.axes[.steering] = steeringState
        state.axes[.throttle] = throttleState
        state.consumedTouchIds = consumedTouchIDs

        return VirtualControlsFrameResult(
            state: state,
            presentation: .hidden
        )
    }
}
```

相对位移映射和手势状态如下：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/TouchpadVirtualControlsDriver.swift
// 函数/作用域: resolvedControlValues(...) / TouchpadGestureState
// 修改后功能: 以 anchorPoint 为原点，把水平位移映射为 steering，把向上位移映射为 throttle；向下拖动只会把油门压回 0，不会产出 brake。
private func resolvedControlValues(
    for gestureState: TouchpadGestureState,
    bounds: CGRect,
    configuration: VirtualControlsSystem.Configuration
) -> (steering: CGFloat, throttle: CGFloat) {
    let touchpad = configuration.touchpad
    let steeringTravel = clamped(
        bounds.width * touchpad.steeringTravelWidthRatio,
        min: touchpad.minimumSteeringTravel,
        max: touchpad.maximumSteeringTravel
    )
    let throttleTravel = clamped(
        bounds.height * touchpad.throttleTravelHeightRatio,
        min: touchpad.minimumThrottleTravel,
        max: touchpad.maximumThrottleTravel
    )

    let horizontalOffset = gestureState.currentPoint.x - gestureState.anchorPoint.x
    let verticalOffset = gestureState.anchorPoint.y - gestureState.currentPoint.y

    let rawSteering = clamped(
        horizontalOffset / max(steeringTravel, 0.001),
        min: -1,
        max: 1
    )
    let throttle = clamped(
        max(verticalOffset, 0) / max(throttleTravel, 0.001),
        min: 0,
        max: 1
    )

    return (
        steering: configuration.adjustedSteeringValue(rawSteering),
        throttle: throttle
    )
}

private struct TouchpadGestureState {
    var touchID: Int?
    var anchorPoint: CGPoint = .zero
    var currentPoint: CGPoint = .zero

    mutating func begin(with touch: TouchPoint) {
        touchID = touch.id
        anchorPoint = touch.location
        currentPoint = touch.location
    }

    mutating func update(with touch: TouchPoint) {
        currentPoint = touch.location
    }

    mutating func clear() {
        touchID = nil
        anchorPoint = .zero
        currentPoint = .zero
    }
}
```

这份新增实现落地了阶段三计划里的关键行为：

1. 只在 `ViewportID.virtualControls` 的有效布局范围内捕获触摸，不会去重新发明底部区域几何。
2. 以按下时位置作为原点，后续拖动增量决定方向和油门。
3. 向上增加油门，向下只会把油门回压到 `0`，不会给 `brake` 轴赋值。
4. `touchEnded` / `touchCancelled` 后会立刻清空 tracked touch，方向和油门回到 idle。
5. 本阶段故意返回 `presentation: .hidden`，说明输入已切换，渲染仍留给阶段四。

## 3. `SliderVirtualControlsDriver.swift`：复用共享 steering 归一化逻辑

阶段三虽然重点是 touchpad，但也顺手把 slider 的 steering dead-zone 归一化改成复用共享入口。这样后续如果要调方向响应，不会出现“slider 调了、touchpad 没调”的分叉。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: adjustedValue(_:for:configuration:)
// 修改前功能: steering dead-zone 与缩放逻辑内联在 slider driver 内部，其他输入模式无法直接复用。
private func adjustedValue(
    _ rawValue: CGFloat,
    for axisKind: VirtualAxisKind,
    configuration: VirtualControlsSystem.Configuration
) -> CGFloat {
    switch axisKind {
    case .steering:
        let magnitude = abs(rawValue)
        guard magnitude > configuration.steeringDeadZoneRatio else {
            return 0
        }

        let scaledMagnitude = min(
            (magnitude - configuration.steeringDeadZoneRatio)
                / max(1 - configuration.steeringDeadZoneRatio, 0.001),
            1
        )
        return rawValue.sign == .minus ? -scaledMagnitude : scaledMagnitude
    case .throttle, .brake:
        return rawValue
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: adjustedValue(_:for:configuration:)
// 修改后功能: slider 的 steering 归一化委托给 VirtualControlsSystem.Configuration，共享同一套 dead-zone 与缩放逻辑。
private func adjustedValue(
    _ rawValue: CGFloat,
    for axisKind: VirtualAxisKind,
    configuration: VirtualControlsSystem.Configuration
) -> CGFloat {
    switch axisKind {
    case .steering:
        return configuration.adjustedSteeringValue(rawValue)
    case .throttle, .brake:
        return rawValue
    }
}
```

这一步没有改变 slider 的对外合同，但解决了一个结构性问题：方向手感的核心算法不再被某一个 driver 私有持有，touchpad 和 slider 后续可以共享同一套 steering 响应。

## 4. 阶段三完成后的实际状态

结合 `git diff`、当前源码和运行验证，这一阶段结束后，系统的真实状态是：

1. `GAMEENGINE_IOS_VIRTUAL_CONTROLS_INPUT_MODE=touchpad` 已经会走独立输入实现，不再落回 slider。
2. touchpad 当前只输出 `steering` 和 `throttle`；`brake` 轴仍保持 idle 值，因此键盘刹车路径没有被改动。
3. `VirtualControlsSystem` 仍沿用 `consumedTouchIds -> gameplayInput 过滤` 语义，底部捕获到的触摸不会泄漏到上层游戏输入。
4. `VirtualControlsFrameResult.presentation` 在 touchpad 模式下当前仍是 `.hidden`；这意味着输入语义已切到 touchpad，但界面上还没有独立触控板视觉，这正是阶段四要补的部分。

## 5. 验证结果

```bash
# 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift 等 3 个阶段三相关文件
# 函数/命令: ReadLints
# 功能说明: 检查阶段三涉及的输入语义文件是否引入新的 IDE 诊断。
No linter errors found.
```

```bash
# 文件路径: 项目根目录
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 验证阶段三改动不会破坏 iOS Simulator 构建。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 项目根目录
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 验证阶段三改动不会破坏 macOS 构建。
** BUILD SUCCEEDED **
```

## 结论

阶段三已经如计划落地完成：触控板模式拥有了真实的输入 driver、相对位移映射、单指捕获与松手归零语义，并且继续复用了现有的触摸消费/输入过滤链路。当前唯一刻意保留的缺口是 touchpad 的 presentation 与渲染，这一部分没有在本轮实现，需进入阶段四继续补齐。
