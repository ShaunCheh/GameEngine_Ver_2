# 20260409_185134_stage4_ios_raw_input

## 记录范围

- 本文件如实记录“实施阶段 4”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff` 和现有代码内容，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把 iOS 原始触摸 / 键盘事件接入统一输入系统，并让 `GameRuntime` 以“帧视角”打印输入摘要。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
- 无新增保留文件

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 4 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
```

## 1. iOSGameView 从“宿主空视图”升级成“原始输入采集层”

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: init(runtime:), didMoveToWindow(), activateInputFocus()
// 修改前功能: 只负责作为 iOS 宿主视图存在，并激活 first responder，没有真正接入原始输入事件。
final class iOSGameView: UIView {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        backgroundColor = .systemBackground
        isMultipleTouchEnabled = true
    }

    override var canBecomeFirstResponder: Bool {
        true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        activateInputFocus()
    }

    func activateInputFocus() {
        guard window != nil else { return }
        _ = becomeFirstResponder()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: touchesBegan/Moved/Ended/Cancelled, pressesBegan/Changed/Ended/Cancelled, forwardTouches(_:phase:), forwardPresses(_:isDown:)
// 修改后功能: 作为平台采集层，直接把 UIKit 原始触摸和键盘事件翻译成 RawInputEvent 并送入 GameRuntime。
final class iOSGameView: UIView {
    weak var runtime: GameRuntime?
    private var touchIdentifiers: [ObjectIdentifier: Int] = [:]
    private var nextTouchIdentifier = 1

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .began)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .moved)
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .ended)
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .cancelled)
        super.touchesCancelled(touches, with: event)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: true)
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: false)
        super.pressesEnded(presses, with: event)
    }
}
```

变更说明：

- `iOSGameView` 不再只是占位宿主，而是正式承担 iOS 平台输入采集职责
- 接入的是 UIKit 原始事件，不是 gesture recognizer
- 事件仍然只做最小翻译，不做游戏语义判断

## 2. 触摸事件接入：稳定触点 ID + 批量转发

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: 不适用
// 修改前功能: 触摸事件没有被接入，运行时拿不到任何 iOS 原始触摸数据。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: forwardTouches(_:phase:), stableTouchIdentifier(for:createIfNeeded:), releaseTouchIdentifier(for:)
// 修改后功能: 维护稳定触点 ID，并把 UIKit 多点触摸按批次转换成 RawTouchEvent -> RawInputEvent。
private func forwardTouches(_ touches: Set<UITouch>, phase: TouchPhase) {
    guard let runtime else { return }

    let events = touches.compactMap { touch -> (touch: UITouch, id: Int)? in
        let identifier = stableTouchIdentifier(for: touch, createIfNeeded: true)
        return (touch, identifier)
    }
    .sorted(by: { $0.id < $1.id })

    for entry in events {
        let touch = entry.touch
        let rawTouch = RawTouchEvent(
            id: entry.id,
            location: touch.location(in: self),
            previousLocation: phase == .began ? nil : touch.previousLocation(in: self)
        )

        switch phase {
        case .began:
            runtime.onRawInput(.touchBegan(rawTouch))
        case .moved:
            runtime.onRawInput(.touchMoved(rawTouch))
        case .ended:
            runtime.onRawInput(.touchEnded(rawTouch))
            releaseTouchIdentifier(for: touch)
        case .cancelled:
            runtime.onRawInput(.touchCancelled(rawTouch))
            releaseTouchIdentifier(for: touch)
        case .stationary:
            break
        }
    }
}

private func stableTouchIdentifier(for touch: UITouch, createIfNeeded: Bool) -> Int {
    let objectIdentifier = ObjectIdentifier(touch)

    if let existingIdentifier = touchIdentifiers[objectIdentifier] {
        return existingIdentifier
    }

    let newIdentifier = nextTouchIdentifier
    nextTouchIdentifier += 1

    if createIfNeeded {
        touchIdentifiers[objectIdentifier] = newIdentifier
    }

    return newIdentifier
}
```

变更说明：

- 使用 `ObjectIdentifier(UITouch)` 维护稳定触点身份
- 触点事件按 `id` 排序后再送入 `GameRuntime`，减少同批次事件顺序抖动
- `ended/cancelled` 时会主动释放触点 ID 映射
- 坐标当前仍保留宿主视图本地坐标，没有提前做 viewport 级转换

## 3. 键盘事件接入：presses -> KeyCode

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: 不适用
// 修改前功能: iOS 平台没有把硬件键盘相关事件接入到统一输入模型。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: pressesBegan(_:with:), pressesChanged(_:with:), pressesEnded(_:with:), pressesCancelled(_:with:), forwardPresses(_:isDown:), keyCode(for:)
// 修改后功能: 把 UIPress/UIPress.key 转成统一 KeyCode，并映射为 keyDown / keyUp 事件。
override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    forwardPresses(presses, isDown: true)
    super.pressesBegan(presses, with: event)
}

override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    forwardPresses(presses, isDown: true)
    super.pressesChanged(presses, with: event)
}

override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    forwardPresses(presses, isDown: false)
    super.pressesEnded(presses, with: event)
}

private func forwardPresses(_ presses: Set<UIPress>, isDown: Bool) {
    guard let runtime else { return }

    let keyCodes = presses.compactMap(keyCode(for:)).sorted(by: { $0.rawValue < $1.rawValue })

    for keyCode in keyCodes {
        if isDown {
            runtime.onRawInput(.keyDown(keyCode))
        } else {
            runtime.onRawInput(.keyUp(keyCode))
        }
    }
}

private func keyCode(for press: UIPress) -> KeyCode? {
    guard let key = press.key else {
        return nil
    }

    return KeyCode(numericCast(key.keyCode.rawValue))
}
```

变更说明：

- 目前先走 `UIPress.key.keyCode` 这条原始键盘路径
- `pressesChanged` 暂时按“仍按下”处理，保持和基础输入模型一致
- 没有引入 `UIKeyCommand`、文本输入、IME 等更高层输入语义

## 4. GameRuntime 日志从“基础帧日志”升级成“帧视角输入摘要”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:)
// 修改前功能: 只打印 frame/dt/pendingEvents，无法在每帧看到具体输入变化。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int) {
    guard frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }

    let deltaMilliseconds = deltaTime * 1000
    let message = String(
        format: "[GameRuntime] frame=%llu dt=%.2fms pendingEvents=%d",
        frameIndex,
        deltaMilliseconds,
        pendingEventCount
    )
    NSLog("%@", message)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:), inputSummary(from:), formatKeyCodes(_:), formatTouches(_:)
// 修改后功能: 仅在有输入变化时追加键盘与触摸摘要，保证日志是“帧视角”而不是“回调视角”。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
    let hasInputChanges =
        !inputFrame.pressedKeysThisFrame.isEmpty
        || !inputFrame.releasedKeysThisFrame.isEmpty
        || !inputFrame.changedTouches.isEmpty

    guard hasInputChanges || frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }

    let deltaMilliseconds = deltaTime * 1000
    var message = String(
        format: "[GameRuntime] frame=%llu dt=%.2fms pendingEvents=%d",
        frameIndex,
        deltaMilliseconds,
        pendingEventCount
    )

    if hasInputChanges {
        message += " \(inputSummary(from: inputFrame))"
    }

    NSLog("%@", message)
}

private func inputSummary(from inputFrame: InputFrame) -> String {
    let keysDown = formatKeyCodes(inputFrame.pressedKeys)
    let keysPressed = formatKeyCodes(inputFrame.pressedKeysThisFrame)
    let keysReleased = formatKeyCodes(inputFrame.releasedKeysThisFrame)
    let touchesBegan = formatTouches(inputFrame.touchesBeganThisFrame)
    let touchesMoved = formatTouches(inputFrame.touchesMovedThisFrame)

    return """
    keysDown=\(keysDown) keysPressed=\(keysPressed) keysReleased=\(keysReleased) activeTouches=\(inputFrame.activeTouches.count) touchesBegan=\(touchesBegan) touchesMoved=\(touchesMoved)
    """
}
```

变更说明：

- 日志触发条件从“固定帧采样点”扩展为“输入有变化时也必须打印”
- 摘要里现在能看到：
  - `keysDown`
  - `keysPressed`
  - `keysReleased`
  - `activeTouches`
  - `touchesBegan`
  - `touchesMoved`
  - `touchesEnded`
  - `touchesCancelled`
- 这保证了触摸和键盘信息最终是在 runtime 的帧边界输出，而不是散落在 UIKit 回调里

## 5. 本轮实际效果

阶段 4 完成后，iOS 输入链路已经变成：

```text
# 路径: 输入链路说明 | 函数: 不适用
# 功能说明: 下面是本轮改动后 iOS 平台到运行时的原始输入流向。
UITouch / UIPress
-> iOSGameView 原始事件回调
-> RawTouchEvent / KeyCode
-> RawInputEvent
-> GameRuntime.onRawInput(...)
-> InputQueue
-> InputSystem.sampleFrame(consuming:)
-> GameRuntime 按帧日志输出
```

## 6. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, stage4_runtime_smoke
# 功能说明: 下面是本轮阶段 4 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
3. ReadLints 未发现新增 lints
4. 额外执行了运行时 smoke 验证，确认 GameRuntime 已按帧输出键盘与触摸摘要
```

```text
# 路径: 阶段4临时 smoke 输出 | 函数: GameRuntime.onFrame(deltaTime:)
# 功能说明: 验证 runtime 已按帧打印 keysPressed / keysReleased / touchesBegan / touchesMoved。
2026-04-09 18:48:03.127 stage4_runtime_smoke[6323:99206668] [GameRuntime] started
2026-04-09 18:48:03.128 stage4_runtime_smoke[6323:99206668] [GameRuntime] frame=1 dt=16.67ms pendingEvents=2 keysDown=[4] keysPressed=[4] keysReleased=[] activeTouches=1 touchesBegan=[#1:began@(20.0,30.0)Δ(0.0,0.0)] touchesMoved=[] touchesEnded=[] touchesCancelled=[]
2026-04-09 18:48:03.128 stage4_runtime_smoke[6323:99206668] [GameRuntime] frame=2 dt=16.67ms pendingEvents=2 keysDown=[] keysPressed=[] keysReleased=[4] activeTouches=1 touchesBegan=[] touchesMoved=[#1:moved@(28.0,36.0)Δ(8.0,6.0)] touchesEnded=[] touchesCancelled=[]
2026-04-09 18:48:03.128 stage4_runtime_smoke[6323:99206668] [GameRuntime] stopped
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: smoke 测试时曾临时创建 .cursor/tmp/Stage4RuntimeSmokeMain.swift 用于命令行验证，验证完成后已删除，没有保留在项目最终改动中。
```

## 7. 本轮结果

- iOS 平台已经真正接入原始触摸与键盘事件
- 没有使用任何手势识别器
- 触摸事件保留了稳定触点 ID 和完整多指数据
- 控制台输出已经从“只有帧号”升级为“按帧打印输入摘要”
- 当前仍未进入：
  - iOS 虚拟手柄语义层
  - `touch-as-mouse`
  - 文本输入 / IME
  - macOS 键鼠采集
