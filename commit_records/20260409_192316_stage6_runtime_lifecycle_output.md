# 20260409_192316_stage6_runtime_lifecycle_output

## 记录范围

- 本文件如实记录“实施阶段 6”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff`、现有源码与实际验证输出，但没有直接粘贴原始 `git diff`。
- 这次修改的目标不是只改日志字符串，而是从根因上补齐 `GameRuntime` 的运行态、焦点态、输入队列处理，以及 iOS / macOS 平台生命周期接线。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Runtime/InputQueue.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
- 无新增保留源码文件

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 6 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/InputQueue.swift
```

## 1. `GameRuntime` 从基础启停，升级为“带焦点态的运行时状态机”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: start(), stop(), pause(), resume(), onRawInput(_), onFocusLost(), onFocusGained()
// 修改前功能: 只有 stopped/running/paused 三态，失焦时只是 pause + clear，恢复时直接 resume，无法区分“显式暂停”与“失焦暂停”。
@MainActor
final class GameRuntime {
    private enum RunState {
        case stopped
        case running
        case paused
    }

    private var runState: RunState = .stopped

    func start() {
        guard runState == .stopped else { return }

        frameIndex = 0
        lastDeltaTime = 0
        inputSystem.resetFrameBoundary()
        runState = .running
        frameDriver.start()
        NSLog("[GameRuntime] started")
    }

    func pause() {
        guard runState == .running else { return }

        runState = .paused
        frameDriver.pause()
        NSLog("[GameRuntime] paused")
    }

    func resume() {
        guard runState == .paused else { return }

        runState = .running
        inputSystem.resetFrameBoundary()
        frameDriver.resume()
        NSLog("[GameRuntime] resumed")
    }

    func onRawInput(_ event: RawInputEvent) {
        inputQueue.enqueue(event)
    }

    func onFocusLost() {
        pause()
        inputQueue.clear()
        inputSystem.clearTransientState()
    }

    func onFocusGained() {
        resume()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: RunState, FocusState, PauseReason, pause(), resume(), onRawInput(_), onFocusLost(), onFocusGained(), setPaused(reason:lifecycleEvent:)
// 修改后功能: 引入焦点态和暂停原因，显式区分“用户主动暂停”和“失焦导致暂停”，并在失焦/暂停期间丢弃新输入，避免恢复后跨帧污染。
@MainActor
final class GameRuntime {
    private enum RunState: String {
        case stopped
        case running
        case paused
    }

    private enum FocusState: String {
        case focused
        case unfocused
    }

    private enum PauseReason: String {
        case explicit
        case focusLost
    }

    private var runState: RunState = .stopped
    private var focusState: FocusState = .focused
    private var pauseReason: PauseReason?
    private var suppressedInputEventCount = 0

    func pause() {
        setPaused(reason: .explicit, lifecycleEvent: "paused")
    }

    func resume() {
        guard runState == .paused, focusState == .focused else { return }

        runState = .running
        pauseReason = nil
        inputSystem.resetFrameBoundary()
        frameDriver.resume()
        logLifecycle(event: "resumed", suppressedInputEvents: consumeSuppressedInputEventCount())
    }

    func onRawInput(_ event: RawInputEvent) {
        guard acceptsRawInput else {
            suppressedInputEventCount += 1
            return
        }

        inputQueue.enqueue(event)
    }

    func onFocusLost() {
        guard focusState == .focused else { return }

        focusState = .unfocused

        if runState == .running {
            setPaused(reason: .focusLost, lifecycleEvent: "focusLost")
            return
        }

        let clearedPendingEvents = clearInputState()
        logLifecycle(event: "focusLost", clearedPendingEvents: clearedPendingEvents)
    }

    func onFocusGained() {
        guard focusState == .unfocused else { return }

        focusState = .focused

        if runState == .paused, pauseReason == .focusLost {
            runState = .running
            pauseReason = nil
            inputSystem.resetFrameBoundary()
            frameDriver.resume()
        }

        logLifecycle(event: "focusGained", suppressedInputEvents: consumeSuppressedInputEventCount())
    }
}
```

变更说明：

- 运行态不再只看 `runState`，还显式追踪 `focusState`
- `pauseReason` 把“显式暂停”和“失焦暂停”分开，避免窗口重新聚焦时误恢复手动暂停
- `onRawInput(_:)` 现在只在 `running + focused` 时接收事件，暂停/失焦期间来的原始输入会被计数并丢弃

## 2. 统一控制台输出格式，并把生命周期日志收口到 `Runtime`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:)
// 修改前功能: 只输出帧日志，生命周期日志是 started / paused / resumed / stopped 的零散短句，日志结构不统一。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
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
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logLifecycle(event:clearedPendingEvents:suppressedInputEvents:frameOverride:), logFrame(deltaTime:pendingEventCount:inputFrame:)
// 修改后功能: 生命周期和帧日志都统一为 key=value 风格，日志里直接带上运行态、焦点态、暂停原因和输入处理结果。
private func logLifecycle(
    event: String,
    clearedPendingEvents: Int = 0,
    suppressedInputEvents: Int = 0,
    frameOverride: UInt64? = nil
) {
    var fields = [
        "kind=lifecycle",
        "event=\(event)",
        "state=\(runState.rawValue)",
        "focus=\(focusState.rawValue)",
        "pauseReason=\(pauseReasonLabel)",
        "frame=\(frameOverride ?? frameIndex)",
        "acceptingInput=\(acceptsRawInput)"
    ]

    if clearedPendingEvents > 0 {
        fields.append("clearedPendingEvents=\(clearedPendingEvents)")
    }

    if suppressedInputEvents > 0 {
        fields.append("suppressedInputs=\(suppressedInputEvents)")
    }

    NSLog("[GameRuntime] %@", fields.joined(separator: " "))
}

private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
    let deltaMilliseconds = deltaTime * 1000
    var fields = [
        "kind=frame",
        "state=\(runState.rawValue)",
        "focus=\(focusState.rawValue)",
        "pauseReason=\(pauseReasonLabel)",
        "frame=\(frameIndex)",
        String(format: "dt=%.2fms", deltaMilliseconds),
        "pendingEvents=\(pendingEventCount)"
    ]

    if hasInputChanges {
        fields.append("input={\(inputSummary(from: inputFrame))}")
    }

    NSLog("[GameRuntime] %@", fields.joined(separator: " "))
}
```

变更说明：

- 生命周期日志统一收口到 `GameRuntime`
- 帧日志和生命周期日志现在都是稳定的 `key=value` 格式
- 新日志能直接看出：
  - 当前 `state`
  - 当前 `focus`
  - 当前 `pauseReason`
  - 本次生命周期动作清掉了多少待处理事件
  - 暂停/失焦期间吞掉了多少输入

## 3. `InputQueue.clear()` 返回清理数量，支持运行时日志如实输出

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputQueue.swift | 函数: clear()
// 修改前功能: 只负责清空队列，但外层运行时无法知道本次到底清掉了多少待处理输入。
func clear() {
    pendingEvents.removeAll(keepingCapacity: true)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputQueue.swift | 函数: clear()
// 修改后功能: 返回被清掉的事件数量，让生命周期日志能如实记录清理结果。
@discardableResult
func clear() -> Int {
    let clearedCount = pendingEvents.count
    pendingEvents.removeAll(keepingCapacity: true)
    return clearedCount
}
```

变更说明：

- 这是阶段 6 的一个基础支点，不是表面细节
- 如果 `clear()` 不返回数量，`GameRuntime` 就只能“猜测”自己清掉了多少输入，日志也不够真实

## 4. iOS 平台补齐前后台生命周期接线，并在失焦时收口触点跟踪状态

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: viewDidLoad(), viewDidAppear(_:), viewWillDisappear(_:)
// 修改前功能: 只有控制器显示/消失时的 start/stop，没有接入 UIApplication 的前后台通知。
override func viewDidLoad() {
    super.viewDidLoad()
    runtime.start()
}

override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    gameView.activateInputFocus()
}

override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    runtime.stop()
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: activateInputFocus()
// 修改前功能: 只有聚焦动作，没有统一的 focusLost / focusGained 收口入口，也不会重置本地触点 ID 映射。
func activateInputFocus() {
    guard window != nil else { return }
    _ = becomeFirstResponder()
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: deinit, viewDidLoad(), viewDidAppear(_:), viewWillDisappear(_:), installApplicationLifecycleObservers(), applicationWillResignActive(_:), applicationDidBecomeActive(_:)
// 修改后功能: 把 iOS 前后台通知接到 GameView，再由 GameView 统一转发给 GameRuntime。
deinit {
    NotificationCenter.default.removeObserver(self)
}

override func viewDidLoad() {
    super.viewDidLoad()
    installApplicationLifecycleObservers()
    runtime.start()
}

override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    gameView.handleFocusGained()
}

override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    gameView.handleFocusLost()
    runtime.stop()
}

private func installApplicationLifecycleObservers() {
    let notificationCenter = NotificationCenter.default
    notificationCenter.addObserver(
        self,
        selector: #selector(applicationWillResignActive(_:)),
        name: UIApplication.willResignActiveNotification,
        object: nil
    )
    notificationCenter.addObserver(
        self,
        selector: #selector(applicationDidBecomeActive(_:)),
        name: UIApplication.didBecomeActiveNotification,
        object: nil
    )
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: handleFocusLost(), handleFocusGained(), resetTouchTracking()
// 修改后功能: iOS 平台在失焦时先清掉本地触点跟踪，再把焦点变化统一转发给 runtime。
func handleFocusLost() {
    resetTouchTracking()
    runtime?.onFocusLost()
}

func handleFocusGained() {
    activateInputFocus()
    runtime?.onFocusGained()
}

private func resetTouchTracking() {
    touchIdentifiers.removeAll(keepingCapacity: true)
    nextTouchIdentifier = 1
}
```

变更说明：

- `iOSViewController` 现在真正处理 `UIApplication` 生命周期
- `iOSGameView` 不再只有“激活输入焦点”这一半逻辑，也补上了“失焦收口”
- 失焦时重置 `touchIdentifiers`，避免 `UITouch -> stable id` 的平台侧缓存残留到恢复之后

## 5. macOS 平台补齐 App 激活态与窗口 key 状态接线

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: viewDidLoad(), viewDidAppear(), viewWillDisappear()
// 修改前功能: 只有视图控制器显示/隐藏时的 start/stop，没有监听 NSApplication 激活态和 NSWindow key 状态变化。
override func viewDidLoad() {
    super.viewDidLoad()
    runtime.start()
}

override func viewDidAppear() {
    super.viewDidAppear()
    gameView.activateInputFocus()
}

override func viewWillDisappear() {
    super.viewWillDisappear()
    runtime.stop()
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: activateInputFocus()
// 修改前功能: 只有聚焦动作，没有把失焦时的鼠标跟踪开关和 runtime 焦点变化一起收口。
func activateInputFocus() {
    window?.acceptsMouseMovedEvents = true
    window?.makeFirstResponder(self)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: deinit, viewDidLoad(), viewDidAppear(), viewWillDisappear(), installLifecycleObservers(), applicationDidResignActive(_:), applicationDidBecomeActive(_:), windowDidResignKey(_:), windowDidBecomeKey(_:), isNotificationForHostingWindow(_:)
// 修改后功能: 把 macOS App 激活态和窗口 key 状态都接到 GameView，再统一转发给 runtime。
deinit {
    NotificationCenter.default.removeObserver(self)
}

override func viewDidLoad() {
    super.viewDidLoad()
    installLifecycleObservers()
    runtime.start()
}

override func viewDidAppear() {
    super.viewDidAppear()
    gameView.handleFocusGained()
}

override func viewWillDisappear() {
    super.viewWillDisappear()
    gameView.handleFocusLost()
    runtime.stop()
}

private func installLifecycleObservers() {
    let notificationCenter = NotificationCenter.default
    notificationCenter.addObserver(
        self,
        selector: #selector(applicationDidResignActive(_:)),
        name: NSApplication.didResignActiveNotification,
        object: nil
    )
    notificationCenter.addObserver(
        self,
        selector: #selector(applicationDidBecomeActive(_:)),
        name: NSApplication.didBecomeActiveNotification,
        object: nil
    )
    notificationCenter.addObserver(
        self,
        selector: #selector(windowDidResignKey(_:)),
        name: NSWindow.didResignKeyNotification,
        object: nil
    )
    notificationCenter.addObserver(
        self,
        selector: #selector(windowDidBecomeKey(_:)),
        name: NSWindow.didBecomeKeyNotification,
        object: nil
    )
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: handleFocusLost(), handleFocusGained()
// 修改后功能: 在 macOS 失焦时关闭 mouseMoved 接收，并把焦点变化统一转发给 runtime。
func handleFocusLost() {
    window?.acceptsMouseMovedEvents = false
    runtime?.onFocusLost()
}

func handleFocusGained() {
    activateInputFocus()
    runtime?.onFocusGained()
}
```

变更说明：

- `macOSViewController` 现在既看应用激活态，也看宿主窗口是不是 key window
- `isNotificationForHostingWindow(_:)` 防止别的窗口通知误伤当前运行时
- `macOSGameView` 失焦时会同步关掉 `acceptsMouseMovedEvents`，把平台层状态和 runtime 状态一起收口

## 6. 本轮实际效果

阶段 6 完成后，生命周期与输入处理链路已经变成：

```text
# 路径: 生命周期输入链路说明 | 函数: 不适用
# 功能说明: 下面是本轮改动后，平台生命周期如何进入 runtime，并避免恢复后消费旧输入。
PlatformNotification
-> ViewController lifecycle observer
-> GameView.handleFocusLost() / handleFocusGained()
-> GameRuntime.onFocusLost() / onFocusGained()
-> FrameDriver.pause() / resume()
-> InputQueue.clear()
-> InputSystem.clearTransientState() / resetFrameBoundary()
-> 按统一格式输出 lifecycle / frame 日志
```

## 7. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, ReadLints, Stage6LifecycleSmokeMain
# 功能说明: 下面是本轮阶段 6 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现本轮新增 lints
4. 额外执行了生命周期 smoke，验证失焦/暂停期间输入被丢弃，恢复后不会跨帧污染
```

```text
# 路径: macOS 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 6 修改后，macOS 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
RegisterWithLaunchServices /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
** BUILD SUCCEEDED **
```

```text
# 路径: iOS Simulator 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 6 修改后，iOS Simulator 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug-iphonesimulator/GameEngine_Ver_2.app
note: Disabling hardened runtime with ad-hoc codesigning. (in target 'GameEngine_Ver_2' from project 'GameEngine_Ver_2')
** BUILD SUCCEEDED **
```

```text
# 路径: 阶段6生命周期 smoke 输出 | 函数: GameRuntime.start(), onFocusLost(), onFocusGained(), pause(), resume(), stop()
# 功能说明: 验证失焦和暂停期间的输入不会在恢复后进入下一帧，并且显式暂停不会被 focusGained 误恢复。
2026-04-09 19:19:45.311 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=started state=running focus=focused pauseReason=none frame=0 acceptingInput=true
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=frame state=running focus=focused pauseReason=none frame=1 dt=16.67ms pendingEvents=2 input={keysDown=[0] keysPressed=[0] keysReleased=[] mouseDown=[] mousePressed=[] mouseReleased=[] pointer=(10.0,20.0) pointerDelta=(1.0,-2.0) scrollDelta=(0.0,0.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]}
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=focusLost state=paused focus=unfocused pauseReason=focusLost frame=1 acceptingInput=false
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=focusGained state=running focus=focused pauseReason=none frame=1 acceptingInput=true suppressedInputs=2
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=frame state=running focus=focused pauseReason=none frame=2 dt=16.67ms pendingEvents=0
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=paused state=paused focus=focused pauseReason=explicit frame=2 acceptingInput=false
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=focusLost state=paused focus=unfocused pauseReason=explicit frame=2 acceptingInput=false
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=focusGained state=paused focus=focused pauseReason=explicit frame=2 acceptingInput=false suppressedInputs=1
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=resumed state=running focus=focused pauseReason=none frame=2 acceptingInput=true
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=frame state=running focus=focused pauseReason=none frame=3 dt=16.67ms pendingEvents=0
2026-04-09 19:19:45.312 stage6_lifecycle_smoke[13265:99269776] [GameRuntime] kind=lifecycle event=stopped state=stopped focus=focused pauseReason=none frame=3 acceptingInput=false
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: 生命周期 smoke 期间临时创建了 .cursor/tmp/Stage6LifecycleSmokeMain.swift 和 .cursor/tmp/stage6_lifecycle_smoke，只用于命令行验证；验证完成后均已删除，没有保留在项目最终改动中。
```

## 8. 本轮结果

- `Runtime` 现在能统一输出帧日志与生命周期日志
- 失焦、恢复、显式暂停、显式恢复的语义已经在 `GameRuntime` 内部收口
- 暂停/失焦期间的输入不会在恢复后跨帧污染下一帧
- iOS / macOS 平台层都补上了真正的生命周期桥接入口
