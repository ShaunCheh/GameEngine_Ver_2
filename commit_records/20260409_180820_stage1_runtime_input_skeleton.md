# 20260409_180820_stage1_runtime_input_skeleton

## 记录范围

- 本文件如实记录“实施阶段 1”后工作区里的当前改动。
- 内容参考了当前 `git status`、`git diff` 和现有文件内容，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把工程从“平台壳 + 占位 `ViewController`”切到“`Engine` / `Runtime` / `Platform` 分层骨架”。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
- 新增文件：
  - `GameEngine_Ver_2/Engine/EngineCore.swift`
  - `GameEngine_Ver_2/Engine/Input/RawInputEvent.swift`
  - `GameEngine_Ver_2/Engine/Input/InputFrame.swift`
  - `GameEngine_Ver_2/Engine/Input/InputSystem.swift`
  - `GameEngine_Ver_2/Runtime/FrameDriver.swift`
  - `GameEngine_Ver_2/Runtime/InputQueue.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
- 未改动但与结果相关：
  - `GameEngine_Ver_2.xcodeproj/project.pbxproj`
  - 该工程使用 filesystem-synchronized group，新建源码文件无需手动追加到 `pbxproj`

## 1. ViewController 职责变化

### 1.1 iOS 控制器

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: viewDidLoad()
// 修改前功能: 控制器自己创建 helloLabel，并负责占位 UI 布局。
override func viewDidLoad() {
    super.viewDidLoad()

    view.backgroundColor = .systemBackground
    view.addSubview(helloLabel)

    NSLayoutConstraint.activate([
        helloLabel.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
        helloLabel.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        helloLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.layoutMarginsGuide.leadingAnchor),
        helloLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.layoutMarginsGuide.trailingAnchor),
    ])
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView(), viewDidAppear(_:), viewWillDisappear(_:)
// 修改后功能: 控制器只负责装配 GameView 与 GameRuntime，并在生命周期里启动/停止 runtime。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private lazy var runtime = GameRuntime(engine: engineCore)
    private lazy var gameView = iOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gameView.activateInputFocus()
        runtime.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        runtime.stop()
    }
}
```

### 1.2 macOS 控制器

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView(), viewDidLoad()
// 修改前功能: 控制器创建普通 NSView，并在内部放置 helloLabel 占位内容。
override func loadView() {
    view = NSView()
}

override func viewDidLoad() {
    super.viewDidLoad()

    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    view.addSubview(helloLabel)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView(), viewDidAppear(), viewWillDisappear()
// 修改后功能: 控制器不再摆放占位控件，只负责装配 macOSGameView 与 GameRuntime。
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

    override func viewWillDisappear() {
        super.viewWillDisappear()
        runtime.stop()
    }
}
```

## 2. Engine 骨架新增

### 2.1 EngineCore

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，工程里没有 engine 与 runtime 之间的统一更新接口。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: update(deltaTime:input:)
// 修改后功能: 定义 EngineCore 协议，并提供阶段 1 占位实现，先把 runtime -> engine 的调用边界固定下来。
@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
final class PlaceholderEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame) {
        // Stage 1 only establishes the runtime-to-engine boundary.
    }
}
```

### 2.2 RawInputEvent

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/RawInputEvent.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，键盘、鼠标、触摸没有统一输入事件模型。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/RawInputEvent.swift | 函数: 不适用（类型定义文件）
// 修改后功能: 建立平台无关的输入事件枚举和基础类型，为后续平台回调映射做统一落点。
struct KeyCode: Hashable {
    let rawValue: UInt16
}

enum MouseButton: Hashable {
    case left
    case right
    case middle
    case other(Int)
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

### 2.3 InputFrame

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputFrame.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，runtime 没有统一的一帧输入快照结构。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputFrame.swift | 函数: 不适用（类型定义文件）
// 修改后功能: 把键盘、鼠标、触摸状态统一汇总成 InputFrame，先把公共读取面钉住。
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

    static let empty = InputFrame()
}
```

### 2.4 InputSystem

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputSystem.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，工程中没有专门负责“帧采样输入”的系统边界。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/Input/InputSystem.swift | 函数: sampleFrame(consuming:), clearTransientState(), resetFrameBoundary()
// 修改后功能: 先建立 InputSystem 的拥有者边界；阶段 1 暂不实现真实帧语义，只返回空快照。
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

## 3. Runtime 骨架新增

### 3.1 FrameDriver

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/FrameDriver.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，工程中没有独立的帧驱动抽象。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/FrameDriver.swift | 函数: installFrameHandler(_:), start(), stop(), pause(), resume(), step(deltaTime:)
// 修改后功能: 定义帧驱动接口，并提供阶段 1 手动驱动实现，为阶段 2 接真实平台帧源留口。
@MainActor
protocol FrameDriver: AnyObject {
    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void)
    func start()
    func stop()
    func pause()
    func resume()
}

@MainActor
final class ManualFrameDriver: FrameDriver {
    private var frameHandler: ((TimeInterval) -> Void)?
    private var isRunning = false
    private var isPaused = false

    func step(deltaTime: TimeInterval) {
        guard isRunning, !isPaused else { return }
        frameHandler?(deltaTime)
    }
}
```

### 3.2 InputQueue

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputQueue.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，原始输入事件没有独立的待处理队列。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputQueue.swift | 函数: enqueue(_:), drainPendingEvents(), clear()
// 修改后功能: 新增输入队列，先把平台输入接入点和帧采样点中间的缓存层独立出来。
@MainActor
final class InputQueue {
    private var pendingEvents: [RawInputEvent] = []

    func enqueue(_ event: RawInputEvent) {
        pendingEvents.append(event)
    }

    func drainPendingEvents() -> [RawInputEvent] {
        let drainedEvents = pendingEvents
        pendingEvents.removeAll(keepingCapacity: true)
        return drainedEvents
    }

    func clear() {
        pendingEvents.removeAll(keepingCapacity: true)
    }
}
```

### 3.3 GameRuntime

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，AppDelegate / ViewController 与未来输入、帧驱动、engine 调度之间没有中心控制面。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: init(...), start(), stop(), onRawInput(_:), onFocusLost(), onFocusGained(), onFrame(deltaTime:)
// 修改后功能: 新增统一运行时，把 FrameDriver、InputQueue、InputSystem、EngineCore 装配成单一调度中心。
@MainActor
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem

    func onRawInput(_ event: RawInputEvent) {
        inputQueue.enqueue(event)
    }

    func onFocusLost() {
        pause()
        inputQueue.clear()
        inputSystem.clearTransientState()
    }

    func onFrame(deltaTime: TimeInterval) {
        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }
}
```

## 4. Platform 宿主视图新增

### 4.1 iOSGameView

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，iOS 平台没有专门承接运行时和未来输入采集的宿主视图。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: init(runtime:), didMoveToWindow(), activateInputFocus()
// 修改后功能: 新增 iOS 宿主视图，先负责多点触控能力和首响应者激活边界。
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

    func activateInputFocus() {
        guard window != nil else { return }
        _ = becomeFirstResponder()
    }
}
```

### 4.2 macOSGameView

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: 不适用（新增文件）
// 修改前功能: 该文件不存在，macOS 平台没有专门承接运行时和未来键鼠输入的宿主视图。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: init(runtime:), viewDidMoveToWindow(), activateInputFocus()
// 修改后功能: 新增 macOS 宿主视图，先负责背景层和 first responder 激活边界。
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

    func activateInputFocus() {
        window?.makeFirstResponder(self)
    }
}
```

## 5. 本次没有改动但需要说明的点

```swift
// 路径: GameEngine_Ver_2.xcodeproj/project.pbxproj | 函数: 不适用
// 说明: 本次没有手动修改 pbxproj。
// 原因: 当前工程使用 filesystem-synchronized group，新建 Swift 文件后可以自动参与目标构建。
// 结果: 实际编译已覆盖这些新增文件，说明工程入口没有丢。
```

## 6. 实际结果

- `AppDelegate -> ViewController -> GameView -> GameRuntime -> EngineCore` 这条链路已经在代码结构上建立。
- `ViewController` 已经从“占位 UI 搭建者”变成“装配入口”。
- `Engine`、`Runtime`、`Platform` 的文件夹和基础类型已经落下。
- `InputSystem`、`FrameDriver`、`InputQueue` 目前都是阶段 1 骨架，还没有进入真实输入采样和真实帧驱动实现。

## 7. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild
# 验证结果:
# 1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
# 2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
# 3. 当前 ReadLints 未发现新增 lints
```
