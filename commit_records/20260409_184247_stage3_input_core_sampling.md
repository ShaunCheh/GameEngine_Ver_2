# 20260409_184247_stage3_input_core_sampling

## 记录范围

- 本文件如实记录“实施阶段 3”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff` 和现有代码内容，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把 `Engine/Input` 从阶段 1 的占位骨架升级成真正可按帧采样的输入核心。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Engine/Input/RawInputEvent.swift`
  - `GameEngine_Ver_2/Engine/Input/InputFrame.swift`
  - `GameEngine_Ver_2/Engine/Input/InputSystem.swift`
- 无新增保留文件

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 3 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Engine/Input/InputFrame.swift
 M GameEngine_Ver_2/Engine/Input/InputSystem.swift
 M GameEngine_Ver_2/Engine/Input/RawInputEvent.swift
```

## 1. RawInputEvent 从“粗粒度触摸事件”升级成“可帧采样的原始输入事件”

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/RawInputEvent.swift | 函数: 不适用（类型定义文件）
// 修改前功能: 输入模型只有最基础的键鼠触摸枚举；触摸统一收口为 .touch(TouchPoint)，还没有 stationary 和原始触摸事件拆分。
struct KeyCode: Hashable {
    let rawValue: UInt16
}

enum TouchPhase: String {
    case began
    case moved
    case ended
    case cancelled
}

struct TouchPoint: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
    var phase: TouchPhase
}

enum RawInputEvent: Equatable {
    case keyDown(KeyCode)
    case keyUp(KeyCode)
    case mouseMove(position: CGPoint, delta: CGVector)
    case mouseButtonDown(button: MouseButton, position: CGPoint?)
    case mouseButtonUp(button: MouseButton, position: CGPoint?)
    case scroll(delta: CGVector)
    case touch(TouchPoint)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/RawInputEvent.swift | 函数: 不适用（类型定义文件）
// 修改后功能: 把触摸原始输入拆成 began/moved/ended/cancelled 四类事件，并为 TouchPoint 增补 stationary 与 delta 语义。
struct KeyCode: Hashable, ExpressibleByIntegerLiteral {
    let rawValue: UInt16

    init(_ rawValue: UInt16) {
        self.rawValue = rawValue
    }

    init(integerLiteral value: UInt16) {
        self.rawValue = value
    }
}

enum TouchPhase: String {
    case began
    case moved
    case stationary
    case ended
    case cancelled

    var isActive: Bool {
        switch self {
        case .began, .moved, .stationary:
            return true
        case .ended, .cancelled:
            return false
        }
    }
}

struct RawTouchEvent: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
}

struct TouchPoint: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
    var phase: TouchPhase

    var delta: CGVector {
        guard let previousLocation else {
            return .zero
        }

        return CGVector(
            dx: location.x - previousLocation.x,
            dy: location.y - previousLocation.y
        )
    }
}

enum RawInputEvent: Equatable {
    case keyDown(KeyCode)
    case keyUp(KeyCode)
    case mouseMove(position: CGPoint, delta: CGVector)
    case mouseButtonDown(button: MouseButton, position: CGPoint?)
    case mouseButtonUp(button: MouseButton, position: CGPoint?)
    case scroll(delta: CGVector)
    case touchBegan(RawTouchEvent)
    case touchMoved(RawTouchEvent)
    case touchEnded(RawTouchEvent)
    case touchCancelled(RawTouchEvent)
}
```

变更说明：

- `KeyCode` 现在支持整数字面量，便于后续测试和平台映射
- `TouchPhase` 补上了 `stationary`，这是帧快照层需要的语义
- 原始触摸事件不再直接携带 `TouchPoint.phase` 作为输入入口，而是先落到 `RawTouchEvent`
- `TouchPoint.delta` 被显式定义，供帧内移动增量消费

## 2. InputFrame 从“长期状态快照”升级成“长期状态 + 本帧边沿语义”

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputFrame.swift | 函数: 不适用（类型定义文件）
// 修改前功能: 只有最基础的 pressedKeys / pressedButtons / pointerPosition / touches，没有本帧边沿和触摸阶段列表。
struct KeyboardState: Equatable {
    var pressedKeys: Set<KeyCode> = []
}

struct MouseState: Equatable {
    var position: CGPoint?
    var delta: CGVector = .zero
    var scrollDelta: CGVector = .zero
    var pressedButtons: Set<MouseButton> = []
}

struct TouchState: Equatable {
    var points: [TouchPoint] = []
}

struct InputFrame: Equatable {
    var keyboard: KeyboardState = .init()
    var mouse: MouseState = .init()
    var touch: TouchState = .init()

    var pressedKeys: Set<KeyCode> { keyboard.pressedKeys }
    var pressedMouseButtons: Set<MouseButton> { mouse.pressedButtons }
    var pointerPosition: CGPoint? { mouse.position }
    var pointerDelta: CGVector { mouse.delta }
    var scrollDelta: CGVector { mouse.scrollDelta }
    var touches: [TouchPoint] { touch.points }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputFrame.swift | 函数: isPressed(_:), changedTouches, activeTouch(id:)
// 修改后功能: 补齐键盘、鼠标、触摸的本帧边沿状态，并把 activeTouches 与 changedTouches 拆开。
struct KeyboardState: Equatable {
    var pressedKeys: Set<KeyCode> = []
    var pressedThisFrame: Set<KeyCode> = []
    var releasedThisFrame: Set<KeyCode> = []

    func isPressed(_ keyCode: KeyCode) -> Bool {
        pressedKeys.contains(keyCode)
    }
}

struct MouseState: Equatable {
    var position: CGPoint?
    var delta: CGVector = .zero
    var scrollDelta: CGVector = .zero
    var pressedButtons: Set<MouseButton> = []
    var pressedButtonsThisFrame: Set<MouseButton> = []
    var releasedButtonsThisFrame: Set<MouseButton> = []
}

struct TouchState: Equatable {
    var activeTouches: [TouchPoint] = []
    var touchesBeganThisFrame: [TouchPoint] = []
    var touchesMovedThisFrame: [TouchPoint] = []
    var touchesEndedThisFrame: [TouchPoint] = []
    var touchesCancelledThisFrame: [TouchPoint] = []

    var changedTouches: [TouchPoint] {
        touchesBeganThisFrame
            + touchesMovedThisFrame
            + touchesEndedThisFrame
            + touchesCancelledThisFrame
    }
}

struct InputFrame: Equatable {
    var serial: UInt64 = 0
    var keyboard: KeyboardState = .init()
    var mouse: MouseState = .init()
    var touch: TouchState = .init()

    var pressedKeysThisFrame: Set<KeyCode> { keyboard.pressedThisFrame }
    var releasedKeysThisFrame: Set<KeyCode> { keyboard.releasedThisFrame }
    var pressedMouseButtonsThisFrame: Set<MouseButton> { mouse.pressedButtonsThisFrame }
    var releasedMouseButtonsThisFrame: Set<MouseButton> { mouse.releasedButtonsThisFrame }
    var activeTouches: [TouchPoint] { touch.activeTouches }
    var touchesBeganThisFrame: [TouchPoint] { touch.touchesBeganThisFrame }
    var touchesMovedThisFrame: [TouchPoint] { touch.touchesMovedThisFrame }
    var touchesEndedThisFrame: [TouchPoint] { touch.touchesEndedThisFrame }
    var touchesCancelledThisFrame: [TouchPoint] { touch.touchesCancelledThisFrame }
    var changedTouches: [TouchPoint] { touch.changedTouches }
}
```

变更说明：

- `InputFrame` 现在既保留“当前仍按住/仍接触”的长期状态，也保留“这一帧刚发生变化”的边沿状态
- 触摸不再只是一组 `points`，而是明确区分：
  - `activeTouches`
  - `touchesBeganThisFrame`
  - `touchesMovedThisFrame`
  - `touchesEndedThisFrame`
  - `touchesCancelledThisFrame`
- 新增 `serial`，为后续调试和消费者校验帧序号提供基础

## 3. InputSystem 从“空实现”升级成“累计状态 + 每帧采样 + stationary 推导”

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputSystem.swift | 函数: sampleFrame(consuming:), clearTransientState(), resetFrameBoundary()
// 修改前功能: 仅保留拥有者边界，sampleFrame 总是返回空快照，没有任何真实输入累计和采样逻辑。
@MainActor
final class InputSystem {
    private(set) var currentFrame: InputFrame = .empty

    func sampleFrame(consuming events: [RawInputEvent]) -> InputFrame {
        _ = events
        currentFrame = .empty
        return currentFrame
    }

    func clearTransientState() {
        currentFrame = .empty
    }

    func resetFrameBoundary() {
        currentFrame = .empty
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputSystem.swift | 函数: sampleFrame(consuming:), clearTransientState(), resetFrameBoundary()
// 修改后功能: 维护长期输入累计状态，并在每帧把 RawInputEvent 转换成带边沿语义的 InputFrame。
@MainActor
final class InputSystem {
    private struct ActiveTouchRecord {
        var id: Int
        var location: CGPoint
    }

    private struct InputAccumulator {
        var pressedKeys: Set<KeyCode> = []
        var pressedMouseButtons: Set<MouseButton> = []
        var pointerPosition: CGPoint?
        var activeTouches: [Int: ActiveTouchRecord] = [:]
    }

    private var accumulator = InputAccumulator()
    private var frameSerial: UInt64 = 0
    private(set) var currentFrame: InputFrame = .empty

    func sampleFrame(consuming events: [RawInputEvent]) -> InputFrame {
        frameSerial += 1

        var keyboard = KeyboardState(pressedKeys: accumulator.pressedKeys)
        var mouse = MouseState(
            position: accumulator.pointerPosition,
            pressedButtons: accumulator.pressedMouseButtons
        )
        var touch = TouchState()
        var activeTouches = accumulator.activeTouches
        var changedActiveTouches: [Int: TouchPoint] = [:]

        for event in events {
            switch event {
            case let .keyDown(keyCode):
                if keyboard.pressedKeys.insert(keyCode).inserted {
                    keyboard.pressedThisFrame.insert(keyCode)
                }

            case let .mouseMove(position, delta):
                mouse.position = position
                mouse.delta = accumulate(mouse.delta, delta)

            case let .touchMoved(rawTouch):
                let previousLocation = rawTouch.previousLocation ?? activeTouches[rawTouch.id]?.location
                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: previousLocation,
                    phase: .moved
                )

                activeTouches[rawTouch.id] = ActiveTouchRecord(id: rawTouch.id, location: rawTouch.location)
                touch.touchesMovedThisFrame.append(touchPoint)
                changedActiveTouches[rawTouch.id] = touchPoint

            case let .touchEnded(rawTouch):
                let previousLocation = rawTouch.previousLocation ?? activeTouches[rawTouch.id]?.location
                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: previousLocation,
                    phase: .ended
                )

                activeTouches.removeValue(forKey: rawTouch.id)
                touch.touchesEndedThisFrame.append(touchPoint)

            default:
                // 其余键盘、鼠标、触摸开始/取消事件同样在这里累计并转成本帧语义。
                break
            }
        }

        accumulator.pressedKeys = keyboard.pressedKeys
        accumulator.pressedMouseButtons = mouse.pressedButtons
        accumulator.pointerPosition = mouse.position
        accumulator.activeTouches = activeTouches

        touch.activeTouches = activeTouches.keys.sorted().compactMap { touchID in
            if let changedTouch = changedActiveTouches[touchID] {
                return changedTouch
            }

            guard let activeTouch = activeTouches[touchID] else {
                return nil
            }

            return TouchPoint(
                id: activeTouch.id,
                location: activeTouch.location,
                previousLocation: activeTouch.location,
                phase: .stationary
            )
        }

        currentFrame = InputFrame(
            serial: frameSerial,
            keyboard: keyboard,
            mouse: mouse,
            touch: touch
        )
        return currentFrame
    }
}
```

变更说明：

- 引入内部累计层 `InputAccumulator`，把“当前持续按下/持续接触的状态”固定下来
- `sampleFrame(consuming:)` 不再返回空值，而是会：
  - 消费原始事件
  - 累积键盘、鼠标、滚轮、指针位置
  - 更新活动触点集合
  - 生成本帧边沿状态
  - 为未变化触点补出 `stationary`
- `resetFrameBoundary()` 不再简单清空，而是会保留长期状态并生成“全 stationary 的当前视图”
- `clearTransientState()` 则真正清空累计状态和帧序号

## 4. 本轮输入语义的实际效果

这次改动后，输入核心已经具备这些行为：

- 按键：
  - `keyDown` 首次出现时进入 `pressedKeysThisFrame`
  - `keyUp` 时进入 `releasedKeysThisFrame`
  - 持续按住时只保留在 `pressedKeys`
- 鼠标：
  - 同一帧多次 `mouseMove` 会累计到 `pointerDelta`
  - `mouseButtonDown` / `mouseButtonUp` 会分别进入对应的本帧按钮边沿集合
  - `scroll` 会累计到 `scrollDelta`
- 触摸：
  - `touchBegan` 进入活动触点并记录到 `touchesBeganThisFrame`
  - `touchMoved` 会计算 `delta`
  - 活动触点若本帧没有变化，会自动转成 `stationary`
  - `touchEnded` / `touchCancelled` 会从活动触点集中移除，并保留在对应的本帧结束列表里

## 5. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, swiftc smoke
# 功能说明: 下面是本轮阶段 3 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现新增 lints
4. 额外执行了 InputSystem 的临时 smoke 验证，输出如下：
```

```text
# 路径: 临时 smoke 验证输出 | 函数: InputSystem.sampleFrame(consuming:)
# 功能说明: 验证按键边沿、鼠标增量和触摸 began/stationary/moved/ended 的帧语义。
frame1 true true 3 -2 1 began
frame2 true true stationary
frame3 true 3 4 moved
frame4 0 1
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: smoke 测试时曾临时创建 .cursor/tmp/InputSystemSmokeMain.swift 用于命令行验证，验证完成后已删除，没有保留在项目最终改动中。
```

## 6. 本轮结果

- `Engine/Input` 已经从阶段 1 的“边界占位”进入“真实帧采样”状态
- `InputSystem` 已经能够在纯 Swift 上下文中独立工作，不依赖平台对象
- 当前阶段仍然没有引入：
  - `touch-as-mouse`
  - gesture 语义
  - 虚拟按键合成
  - 文本输入 / IME
- 下一步可以直接进入阶段 4，把 `iOSGameView` 的原始触摸与键盘回调接到这套 `RawInputEvent` 上
