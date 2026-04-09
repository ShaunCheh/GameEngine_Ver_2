# 20260409_190825_stage5_macos_keyboard_mouse

## 记录范围

- 本文件如实记录“实施阶段 5”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff` 和现有代码内容，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把 macOS 键盘、修饰键、鼠标、滚轮事件接入统一输入系统，并让 `GameRuntime` 在帧边界输出键鼠摘要。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
- 无新增保留文件

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 5 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
```

## 1. macOSGameView 从“宿主空视图”升级成“键鼠事件采集层”

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: init(runtime:), viewDidMoveToWindow(), activateInputFocus()
// 修改前功能: 只负责作为 macOS 宿主视图存在，并激活 first responder，没有真正接入键鼠事件。
final class macOSGameView: NSView {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        activateInputFocus()
    }

    func activateInputFocus() {
        window?.makeFirstResponder(self)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: updateTrackingAreas(), keyDown(with:), keyUp(with:), flagsChanged(with:), mouseMoved(with:), mouseDown(with:), scrollWheel(with:)
// 修改后功能: 作为 macOS 平台采集层，直接把 AppKit 原始键盘、修饰键、鼠标和滚轮事件翻译成 RawInputEvent。
final class macOSGameView: NSView {
    weak var runtime: GameRuntime?
    private var mouseTrackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool {
        true
    }

    override var isFlipped: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
        activateInputFocus()
    }

    override func updateTrackingAreas() {
        if let mouseTrackingArea {
            removeTrackingArea(mouseTrackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )

        addTrackingArea(trackingArea)
        mouseTrackingArea = trackingArea

        super.updateTrackingAreas()
    }
}
```

变更说明：

- `macOSGameView` 现在正式承担 AppKit 原始输入接线职责
- 补了 `NSTrackingArea` 和 `acceptsMouseMovedEvents`，保证鼠标移动事件能持续进入视图
- `isFlipped = true`，让视图本地坐标的 Y 方向更接近 iOS 的上左原点习惯

## 2. 键盘与修饰键事件接入

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: 不适用
// 修改前功能: macOS 平台没有把 keyDown / keyUp / flagsChanged 接到统一输入模型。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: keyDown(with:), keyUp(with:), flagsChanged(with:), forwardKeyEvent(_:isDown:), modifierKeyState(for:)
// 修改后功能: 把普通按键和修饰键变化映射为统一的 keyDown / keyUp 事件。
override func keyDown(with event: NSEvent) {
    forwardKeyEvent(event, isDown: true)
}

override func keyUp(with event: NSEvent) {
    forwardKeyEvent(event, isDown: false)
}

override func flagsChanged(with event: NSEvent) {
    guard let runtime, let isDown = modifierKeyState(for: event) else {
        return
    }

    let keyCode = KeyCode(event.keyCode)
    if isDown {
        runtime.onRawInput(.keyDown(keyCode))
    } else {
        runtime.onRawInput(.keyUp(keyCode))
    }
}

private func modifierKeyState(for event: NSEvent) -> Bool? {
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

    switch event.keyCode {
    case 54, 55:
        return flags.contains(.command)
    case 56, 60:
        return flags.contains(.shift)
    case 58, 61:
        return flags.contains(.option)
    case 59, 62:
        return flags.contains(.control)
    case 57:
        return flags.contains(.capsLock)
    case 63:
        return flags.contains(.function)
    default:
        return nil
    }
}
```

变更说明：

- 普通按键走 `keyDown / keyUp`
- 修饰键单独通过 `flagsChanged` 处理，避免把修饰键状态混进字符输入路径
- 当前直接使用 `event.keyCode` 映射成统一 `KeyCode`

## 3. 鼠标与滚轮事件接入

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: 不适用
// 修改前功能: macOS 平台没有接入鼠标移动、按钮、拖拽和滚轮事件。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: mouseMoved(with:), mouseDragged(with:), mouseDown(with:), mouseUp(with:), scrollWheel(with:), forwardPointerEvent(_), forwardMouseButtonEvent(_:isDown:)
// 修改后功能: 把鼠标位置、位移、按钮和滚轮统一映射成 RawInputEvent。
override func mouseMoved(with event: NSEvent) {
    forwardPointerEvent(event)
}

override func mouseDragged(with event: NSEvent) {
    forwardPointerEvent(event)
}

override func rightMouseDragged(with event: NSEvent) {
    forwardPointerEvent(event)
}

override func otherMouseDragged(with event: NSEvent) {
    forwardPointerEvent(event)
}

override func mouseDown(with event: NSEvent) {
    forwardMouseButtonEvent(event, isDown: true)
}

override func mouseUp(with event: NSEvent) {
    forwardMouseButtonEvent(event, isDown: false)
}

override func scrollWheel(with event: NSEvent) {
    guard let runtime else { return }

    let delta = CGVector(
        dx: -event.scrollingDeltaX,
        dy: -event.scrollingDeltaY
    )
    runtime.onRawInput(.scroll(delta: delta))
}

private func forwardPointerEvent(_ event: NSEvent) {
    guard let runtime else { return }

    let position = pointerPosition(for: event)
    let delta = CGVector(dx: event.deltaX, dy: -event.deltaY)
    runtime.onRawInput(.mouseMove(position: position, delta: delta))
}

private func forwardMouseButtonEvent(_ event: NSEvent, isDown: Bool) {
    guard let runtime else { return }

    let position = pointerPosition(for: event)
    let button = mouseButton(for: Int(event.buttonNumber))

    if isDown {
        runtime.onRawInput(.mouseButtonDown(button: button, position: position))
    } else {
        runtime.onRawInput(.mouseButtonUp(button: button, position: position))
    }
}
```

变更说明：

- 鼠标移动和各类拖拽事件统一走 `forwardPointerEvent`
- 左/右/其他按钮统一走 `forwardMouseButtonEvent`
- 滚轮方向在平台层统一做了符号归一，减少不同平台日志含义相反的问题
- 鼠标位置统一转成视图本地坐标再入系统

## 4. GameRuntime 输入日志从“键盘/触摸摘要”扩展到“键盘/鼠标/滚轮/触摸摘要”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:), inputSummary(from:)
// 修改前功能: 输入变化判断和日志摘要主要关注键盘与触摸，对鼠标按钮、指针增量和滚轮没有明确输出。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
    let hasInputChanges =
        !inputFrame.pressedKeysThisFrame.isEmpty
        || !inputFrame.releasedKeysThisFrame.isEmpty
        || !inputFrame.changedTouches.isEmpty

    // ...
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

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:), inputSummary(from:), formatMouseButtons(_:), formatPoint(_:), formatVector(_:), isZero(_:)
// 修改后功能: 把鼠标按钮、指针位置/位移、滚轮增量纳入帧级输入变化判断与摘要输出。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
    let hasInputChanges =
        pendingEventCount > 0
        || !inputFrame.pressedKeysThisFrame.isEmpty
        || !inputFrame.releasedKeysThisFrame.isEmpty
        || !inputFrame.pressedMouseButtonsThisFrame.isEmpty
        || !inputFrame.releasedMouseButtonsThisFrame.isEmpty
        || !isZero(inputFrame.pointerDelta)
        || !isZero(inputFrame.scrollDelta)
        || !inputFrame.changedTouches.isEmpty

    // ...
}

private func inputSummary(from inputFrame: InputFrame) -> String {
    let mouseButtonsDown = formatMouseButtons(inputFrame.pressedMouseButtons)
    let mouseButtonsPressed = formatMouseButtons(inputFrame.pressedMouseButtonsThisFrame)
    let mouseButtonsReleased = formatMouseButtons(inputFrame.releasedMouseButtonsThisFrame)
    let pointerPosition = formatPoint(inputFrame.pointerPosition)
    let pointerDelta = formatVector(inputFrame.pointerDelta)
    let scrollDelta = formatVector(inputFrame.scrollDelta)

    return """
    keysDown=\(keysDown) keysPressed=\(keysPressed) keysReleased=\(keysReleased) mouseDown=\(mouseButtonsDown) mousePressed=\(mouseButtonsPressed) mouseReleased=\(mouseButtonsReleased) pointer=\(pointerPosition) pointerDelta=\(pointerDelta) scrollDelta=\(scrollDelta) activeTouches=\(inputFrame.activeTouches.count) touchesBegan=\(touchesBegan) touchesMoved=\(touchesMoved) touchesEnded=\(touchesEnded) touchesCancelled=\(touchesCancelled)
    """
}
```

变更说明：

- 输入变化判定不再只看键盘和触摸，也会考虑：
  - `pendingEvents`
  - 鼠标按钮边沿
  - `pointerDelta`
  - `scrollDelta`
- 帧日志现在能够完整表达阶段 5 关心的 macOS 输入信息

## 5. 本轮实际效果

阶段 5 完成后，macOS 输入链路已经变成：

```text
# 路径: 输入链路说明 | 函数: 不适用
# 功能说明: 下面是本轮改动后 macOS 平台到运行时的原始输入流向。
NSEvent
-> macOSGameView 原始事件回调
-> RawInputEvent
-> GameRuntime.onRawInput(...)
-> InputQueue
-> InputSystem.sampleFrame(consuming:)
-> GameRuntime 按帧日志输出
```

## 6. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, stage5_runtime_smoke, stage5_macos_view_smoke
# 功能说明: 下面是本轮阶段 5 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现新增 lints
4. 额外执行了运行时摘要 smoke，确认鼠标与滚轮摘要会按帧输出
5. 额外执行了 macOSGameView 事件转发 smoke，确认键盘、修饰键和鼠标按钮事件能进入 runtime
```

```text
# 路径: 阶段5运行时摘要 smoke 输出 | 函数: GameRuntime.onFrame(deltaTime:)
# 功能说明: 验证 runtime 已按帧打印 keys / mouse / pointer / scroll 摘要。
2026-04-09 19:06:44.688 stage5_runtime_smoke[9863:99240733] [GameRuntime] started
2026-04-09 19:06:44.689 stage5_runtime_smoke[9863:99240733] [GameRuntime] frame=1 dt=16.67ms pendingEvents=4 keysDown=[0] keysPressed=[0] keysReleased=[] mouseDown=[L] mousePressed=[L] mouseReleased=[] pointer=(40.0,50.0) pointerDelta=(6.0,-4.0) scrollDelta=(-2.0,3.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]
2026-04-09 19:06:44.690 stage5_runtime_smoke[9863:99240733] [GameRuntime] frame=2 dt=16.67ms pendingEvents=2 keysDown=[] keysPressed=[] keysReleased=[0] mouseDown=[] mousePressed=[] mouseReleased=[L] pointer=(44.0,52.0) pointerDelta=(0.0,0.0) scrollDelta=(0.0,0.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]
2026-04-09 19:06:44.690 stage5_runtime_smoke[9863:99240733] [GameRuntime] stopped
```

```text
# 路径: 阶段5 macOSGameView smoke 输出 | 函数: keyDown(with:), flagsChanged(with:), mouseDown(with:)
# 功能说明: 验证 macOSGameView 采集的键盘、修饰键和鼠标按钮事件确实进入 runtime。
2026-04-09 19:07:23.087 stage5_macos_view_smoke[9939:99241641] [GameRuntime] started
2026-04-09 19:07:23.087 stage5_macos_view_smoke[9939:99241641] [GameRuntime] frame=1 dt=16.67ms pendingEvents=4 keysDown=[0,56] keysPressed=[0,56] keysReleased=[] mouseDown=[L] mousePressed=[L] mouseReleased=[] pointer=(30.0,110.0) pointerDelta=(0.0,0.0) scrollDelta=(0.0,0.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]
2026-04-09 19:07:23.087 stage5_macos_view_smoke[9939:99241641] [GameRuntime] frame=2 dt=16.67ms pendingEvents=3 keysDown=[] keysPressed=[] keysReleased=[0,56] mouseDown=[] mousePressed=[] mouseReleased=[L] pointer=(30.0,110.0) pointerDelta=(0.0,0.0) scrollDelta=(0.0,0.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]
2026-04-09 19:07:23.087 stage5_macos_view_smoke[9939:99241641] [GameRuntime] stopped
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: smoke 测试时曾临时创建 .cursor/tmp/Stage5RuntimeSmokeMain.swift 和 .cursor/tmp/Stage5MacOSViewSmokeMain.swift，用于命令行验证；验证完成后均已删除，没有保留在项目最终改动中。
```

## 7. 本轮结果

- macOS 平台已经真正接入键盘、修饰键、鼠标移动、按钮和滚轮事件
- `GameRuntime` 已能按帧输出完整的键鼠摘要
- 当前仍未进入：
  - 生命周期更细粒度收口
  - 失焦时状态冻结/清空策略细化
  - 输入日志噪声进一步压缩
  - 虚拟控件语义层
