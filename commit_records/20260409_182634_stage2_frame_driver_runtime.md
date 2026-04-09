# 20260409_182634_stage2_frame_driver_runtime

## 记录范围

- 本文件如实记录“实施阶段 2”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff` 和现有文件内容，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把阶段 1 的手动骨架推进到“真实平台帧驱动 + `GameRuntime` 帧状态管理 + 基础帧日志”。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
- 新增文件：
  - `GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift`
  - `GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift`

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 2 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
?? GameEngine_Ver_2/Runtime/iOS/
?? GameEngine_Ver_2/Runtime/macOS/
```

## 1. ViewController 从“默认 runtime”切到“显式平台帧驱动”

### 1.1 iOS 控制器

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, viewDidAppear(_:)
// 修改前功能: 控制器直接使用默认 GameRuntime，并在 viewDidAppear 时启动 runtime。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private lazy var runtime = GameRuntime(engine: engineCore)
    private lazy var gameView = iOSGameView(runtime: runtime)

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gameView.activateInputFocus()
        runtime.start()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, viewDidLoad(), viewDidAppear(_:)
// 修改后功能: 显式注入 iOSDisplayLinkFrameDriver，并把 runtime 启动时机前移到 viewDidLoad。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)

    override func viewDidLoad() {
        super.viewDidLoad()
        runtime.start()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gameView.activateInputFocus()
    }
}
```

变更说明：

- `GameRuntime` 不再依赖默认的 `ManualFrameDriver`
- iOS 平台明确切到 `CADisplayLink` 驱动
- 启动时机从 `viewDidAppear` 前移到 `viewDidLoad`，让 runtime 更早进入主动调度状态

### 1.2 macOS 控制器

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义, loadView(), viewDidAppear()
// 修改前功能: 控制器直接使用默认 GameRuntime，并在 viewDidAppear 时启动 runtime。
final class macOSViewController: NSViewController {
    private let engineCore = PlaceholderEngineCore()
    private lazy var runtime = GameRuntime(engine: engineCore)
    private lazy var gameView = macOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        gameView.activateInputFocus()
        runtime.start()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义, loadView(), viewDidLoad(), viewDidAppear()
// 修改后功能: 显式注入 macOSDisplayLinkFrameDriver，把 display link 绑定到宿主视图，并在 viewDidLoad 提前启动 runtime。
final class macOSViewController: NSViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = macOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        runtime.start()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        gameView.activateInputFocus()
    }
}
```

变更说明：

- macOS 侧新增了 `attach(to:)`，把帧驱动和宿主 `NSView` 绑定
- 运行时不再等待 `viewDidAppear` 才进入运行态
- 视图显示后的职责收缩为“激活输入焦点”

## 2. GameRuntime 从阶段 1 骨架升级为有状态的帧调度中心

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: init(...), start(), stop(), pause(), resume(), onFrame(deltaTime:)
// 修改前功能: 只有最基础的 frameDriver / inputQueue / inputSystem / engine 装配，缺少运行态、帧计数和基础日志。
@MainActor
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem

    func start() {
        frameDriver.start()
    }

    func stop() {
        frameDriver.stop()
        clearInputState()
    }

    func pause() {
        frameDriver.pause()
    }

    func resume() {
        frameDriver.resume()
    }

    func onFrame(deltaTime: TimeInterval) {
        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: start(), stop(), pause(), resume(), onFrame(deltaTime:), logFrame(deltaTime:pendingEventCount:)
// 修改后功能: 新增运行态、帧计数、deltaTime 记录、注入式构造和基础 NSLog 帧日志。
@MainActor
final class GameRuntime {
    private enum RunState {
        case stopped
        case running
        case paused
    }

    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem
    private var runState: RunState = .stopped

    private(set) var frameIndex: UInt64 = 0
    private(set) var lastDeltaTime: TimeInterval = 0

    convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
        self.init(
            engine: engine,
            frameDriver: frameDriver,
            inputQueue: InputQueue(),
            inputSystem: InputSystem()
        )
    }

    func start() {
        guard runState == .stopped else { return }

        frameIndex = 0
        lastDeltaTime = 0
        inputSystem.resetFrameBoundary()
        runState = .running
        frameDriver.start()
        NSLog("[GameRuntime] started")
    }

    func onFrame(deltaTime: TimeInterval) {
        guard runState == .running else { return }

        frameIndex += 1
        lastDeltaTime = deltaTime

        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }
}
```

变更说明：

- 新增 `RunState`，避免重复启动、暂停状态误推进
- 新增 `frameIndex`、`lastDeltaTime`，把 runtime 的帧时序状态固定下来
- 新增接收外部 `frameDriver` 的便利构造器，让平台显式注入帧源
- 新增 `NSLog` 帧日志，便于直接在原生 app 控制台验证运行状态

## 3. iOS 真实帧驱动新增

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，iOS 侧没有真实的 display link 帧驱动实现。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: start(), stop(), pause(), resume(), onDisplayLinkTick(_:)
// 修改后功能: 新增基于 CADisplayLink 的 iOS 帧驱动，实现真实平台帧回调到 runtime 的桥接。
@MainActor
final class iOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    func start() {
        if let displayLink {
            lastTimestamp = nil
            displayLink.isPaused = false
            return
        }

        let displayLink = CADisplayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
        displayLink.add(to: .main, forMode: .common)

        self.displayLink = displayLink
        lastTimestamp = nil
    }

    @objc
    private func onDisplayLinkTick(_ displayLink: CADisplayLink) {
        let deltaTime: TimeInterval

        if let lastTimestamp {
            deltaTime = max(displayLink.timestamp - lastTimestamp, 0)
        } else {
            deltaTime = max(displayLink.targetTimestamp - displayLink.timestamp, 0)
        }

        lastTimestamp = displayLink.timestamp
        frameHandler?(deltaTime)
    }
}
```

变更说明：

- iOS 平台现在不再依赖手动 `step`
- 第一帧和后续帧的 `deltaTime` 分开处理
- 帧回调在主线程 `RunLoop.main` 上调度

## 4. macOS 真实帧驱动新增

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，macOS 侧没有真实的 display link 帧驱动实现。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift | 函数: attach(to:), start(), stop(), pause(), resume(), onDisplayLinkTick(_:)
// 修改后功能: 新增基于 NSView.displayLink(target:selector:) 的 macOS 帧驱动，并要求先绑定宿主视图。
@MainActor
final class macOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private weak var hostView: NSView?
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    func attach(to view: NSView) {
        hostView = view
    }

    func start() {
        if let displayLink {
            lastTimestamp = nil
            displayLink.isPaused = false
            return
        }

        guard let hostView else {
            assertionFailure("macOSDisplayLinkFrameDriver requires a host view before start()")
            return
        }

        let displayLink = hostView.displayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
        displayLink.add(to: .main, forMode: .common)

        self.displayLink = displayLink
        lastTimestamp = nil
    }
}
```

变更说明：

- macOS 侧最终采用了新的 AppKit `displayLink(target:selector:)`
- 没有继续保留旧的 `CVDisplayLink` 方案
- 驱动和 `NSView` 绑定，更符合“宿主视图提供显示节奏”的架构边界

## 5. 启动链路与日志的实际变化

修改前：

```text
# 路径: 运行行为 | 函数: 不适用
# 修改前功能: 只有阶段 1 的手动 FrameDriver 骨架，实际没有真实平台帧节奏，也没有基础帧日志。
```

修改后：

```text
# 路径: macOS 应用实际运行输出 | 函数: GameRuntime.start(), GameRuntime.onFrame(deltaTime:), GameRuntime.logFrame(deltaTime:pendingEventCount:)
# 修改后功能: 原生应用启动后，runtime 会立刻进入运行态并持续打印基础帧日志。
2026-04-09 18:23:14.712 GameEngine_Ver_2[2275:99161056] [GameRuntime] started
2026-04-09 18:23:14.746 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=1 dt=16.67ms pendingEvents=0
2026-04-09 18:23:14.823 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=2 dt=79.32ms pendingEvents=0
2026-04-09 18:23:14.840 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=3 dt=17.22ms pendingEvents=0
2026-04-09 18:23:14.856 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=4 dt=16.67ms pendingEvents=0
2026-04-09 18:23:14.873 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=5 dt=16.67ms pendingEvents=0
2026-04-09 18:23:16.790 GameEngine_Ver_2[2275:99161056] [GameRuntime] frame=120 dt=16.67ms pendingEvents=0
```

## 6. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, app launch
# 功能说明: 下面是本轮阶段 2 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现新增 lints
4. macOS 原生应用实际运行验证通过，已看到 started 和 frame 日志
5. 验证完成后已停止后台验证进程，没有遗留常驻进程
```

## 7. 本轮结果

- 阶段 1 的 `ManualFrameDriver` 骨架已经被真实平台帧源补上
- `GameRuntime` 已经具备“主动调度中心”的基本形态
- iOS / macOS 两侧都已经有各自明确的每帧驱动入口
- 当前仍未进入输入采样规则实现，`InputSystem` 依然是下一阶段的重点
