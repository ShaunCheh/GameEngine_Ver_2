# 20260409_203804_stage7_render_surface_pipeline

## 记录范围

- 本文件如实记录“实施阶段 7”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff`、现有源码与本轮验证输出，但没有直接粘贴原始 `git diff`。
- 这次修改的目标不是提前实现渲染系统，而是把后续渲染、自绘 overlay、输入后置语义层真正需要的宿主边界和帧级挂点先留对。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
- 新增文件：
  - `GameEngine_Ver_2/Runtime/RenderSurface.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 7 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
?? GameEngine_Ver_2/Runtime/RenderSurface.swift
?? GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
```

## 1. 新增跨平台渲染宿主快照抽象

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 7 之前没有统一的 render surface 快照抽象，runtime 无法用平台无关的方式获取逻辑尺寸、像素尺寸和 safe area。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: pixelSize, currentRenderSurfaceSnapshot()
// 修改后功能: 定义跨平台渲染宿主快照和宿主提供协议，后续渲染器、自绘 overlay、布局系统都可以只依赖这层抽象。
import CoreGraphics
import Foundation

struct RuntimeInsets: Equatable {
    var top: CGFloat = 0
    var left: CGFloat = 0
    var bottom: CGFloat = 0
    var right: CGFloat = 0

    static let zero = RuntimeInsets()
}

struct RenderSurfaceSnapshot: Equatable {
    var logicalSize: CGSize = .zero
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }
}

@MainActor
protocol RenderSurfaceProviding: AnyObject {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot
}
```

变更说明：

- `RenderSurfaceSnapshot` 只暴露后续真正需要的宿主信息
- `pixelSize` 在抽象层统一收口，后面不需要让渲染器自己重复算 `logicalSize * scale`
- `RenderSurfaceProviding` 让 `GameView` 成为未来的渲染宿主，而不是只做输入容器

## 2. 新增运行时帧管线挂点，明确“采样后”和“更新后”两个阶段

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 7 之前 runtime 没有正式的帧上下文和扩展挂点，后续要接输入语义层或渲染器只能继续拆主循环。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: processFrameInput(_:), renderFrame(_:)
// 修改后功能: 定义统一的帧上下文，以及“输入采样后消费者”和“engine update 后渲染器”两个扩展协议。
import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var input: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    func processFrameInput(_ context: RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

变更说明：

- `RuntimeFrameContext` 把帧序号、`deltaTime`、`InputFrame`、`renderSurface` 收口在一起
- `RuntimeFrameInputConsumer` 是后续输入语义层的挂点
- `RuntimeFrameRenderer` 是后续渲染 / overlay / presentation 的挂点

## 3. `GameRuntime` 主循环升级为“输入采样 -> 输入消费者 -> Engine -> 渲染器”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: 属性定义, onFrame(deltaTime:), logLifecycle(...)
// 修改前功能: runtime 只有输入采样和 engine.update，没有 render surface 抽象，也没有帧级消费者/渲染器插入点。
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem

    func onFrame(deltaTime: TimeInterval) {
        guard runState == .running else { return }

        frameIndex += 1
        lastDeltaTime = deltaTime

        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count, inputFrame: inputFrame)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: attachRenderSurfaceProvider(_:), addFrameInputConsumer(_:), addFrameRenderer(_:), onFrame(deltaTime:), currentRenderSurfaceSnapshot(), dispatchFrameInputConsumers(_), dispatchFrameRenderers(_), renderSurfaceSummary(_:)
// 修改后功能: runtime 现在能持有渲染宿主提供者，并在每帧显式分出输入消费者阶段和渲染器阶段。
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem
    private var renderSurfaceProvider: (any RenderSurfaceProviding)?
    private var frameInputConsumers: [any RuntimeFrameInputConsumer] = []
    private var frameRenderers: [any RuntimeFrameRenderer] = []

    func attachRenderSurfaceProvider(_ provider: any RenderSurfaceProviding) {
        renderSurfaceProvider = provider
    }

    func addFrameInputConsumer(_ consumer: any RuntimeFrameInputConsumer) {
        frameInputConsumers.append(consumer)
    }

    func addFrameRenderer(_ renderer: any RuntimeFrameRenderer) {
        frameRenderers.append(renderer)
    }

    func onFrame(deltaTime: TimeInterval) {
        guard runState == .running else { return }

        frameIndex += 1
        lastDeltaTime = deltaTime

        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        let frameContext = RuntimeFrameContext(
            frameIndex: frameIndex,
            deltaTime: deltaTime,
            input: inputFrame,
            renderSurface: currentRenderSurfaceSnapshot()
        )

        logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count, inputFrame: inputFrame)
        dispatchFrameInputConsumers(frameContext)
        engine.update(deltaTime: deltaTime, input: inputFrame)
        dispatchFrameRenderers(frameContext)
    }
}
```

变更说明：

- `GameRuntime` 不再只负责“采样完就 update”
- 现在已经把未来帧管线顺序钉死为：
  - 原始事件采样成 `InputFrame`
  - 前置输入消费者处理
  - `EngineCore.update(...)`
  - 后置渲染器处理
- 这一步以后接虚拟控件语义层或渲染器，不需要再推翻主循环

## 4. 生命周期日志补上宿主 surface 摘要

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logLifecycle(...)
// 修改前功能: 生命周期日志只包含 state / focus / pauseReason 等运行态，不包含宿主视图尺寸和 safe area 信息。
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

    NSLog("[GameRuntime] %@", fields.joined(separator: " "))
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logLifecycle(...), renderSurfaceSummary(_:)
// 修改后功能: 生命周期日志现在会带上 render surface 快照摘要，方便后续验证宿主尺寸、像素比和 safe area 是否正确传入 runtime。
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

    if let renderSurfaceSummary = renderSurfaceSummary(currentRenderSurfaceSnapshot()) {
        fields.append("surface={\(renderSurfaceSummary)}")
    }

    NSLog("[GameRuntime] %@", fields.joined(separator: " "))
}

private func renderSurfaceSummary(_ snapshot: RenderSurfaceSnapshot?) -> String? {
    guard let snapshot else {
        return nil
    }

    let logicalSize = String(format: "(%.1f,%.1f)", snapshot.logicalSize.width, snapshot.logicalSize.height)
    let pixelSize = String(format: "(%.1f,%.1f)", snapshot.pixelSize.width, snapshot.pixelSize.height)

    return "logicalSize=\(logicalSize) pixelSize=\(pixelSize) scale=\(String(format: "%.2f", snapshot.scale)) ..."
}
```

变更说明：

- 现在 runtime 自己就能输出宿主 surface 摘要
- 这为后续验证：
  - Metal/其他 surface 的尺寸是否正确
  - 自绘 overlay 的布局输入是否正确
  - safe area 是否正确进入 runtime
  提供了统一出口

## 5. `GameView` 正式成为 render surface provider

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: 类定义
// 修改前功能: iOSGameView 只承担输入宿主和原始输入采集，不向 runtime 暴露任何 surface 快照。
final class iOSGameView: UIView {
    weak var runtime: GameRuntime?
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: 类定义
// 修改前功能: macOSGameView 也只承担输入采集，不向 runtime 暴露跨平台 surface 信息。
final class macOSGameView: NSView {
    weak var runtime: GameRuntime?
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改后功能: iOSGameView 现在既是输入宿主，也是 runtime 的 render surface provider。
final class iOSGameView: UIView, RenderSurfaceProviding {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
        let scale = max(window?.screen.scale ?? contentScaleFactor, 1)
        let safeArea = safeAreaInsets

        return RenderSurfaceSnapshot(
            logicalSize: bounds.size,
            scale: scale,
            safeAreaInsets: RuntimeInsets(
                top: safeArea.top,
                left: safeArea.left,
                bottom: safeArea.bottom,
                right: safeArea.right
            ),
            isVisible: window != nil && !isHidden && alpha > 0 && bounds.width > 0 && bounds.height > 0
        )
    }
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改后功能: macOSGameView 以统一快照形式向 runtime 暴露逻辑尺寸、backing scale、safe area 和可见性。
final class macOSGameView: NSView, RenderSurfaceProviding {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
        let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1, 1)
        let safeArea = safeAreaInsets

        return RenderSurfaceSnapshot(
            logicalSize: bounds.size,
            scale: scale,
            safeAreaInsets: RuntimeInsets(
                top: safeArea.top,
                left: safeArea.left,
                bottom: safeArea.bottom,
                right: safeArea.right
            ),
            isVisible: window != nil && !isHidden && bounds.width > 0 && bounds.height > 0
        )
    }
}
```

变更说明：

- `GameView` 的职责现在更接近“渲染宿主 + 输入宿主”
- iOS 与 macOS 都已经把平台相关尺寸细节统一折叠到 `RenderSurfaceSnapshot`
- 这样以后无论切到 `MTKView` 还是自绘 overlay，都不需要推翻输入系统边界

## 6. 控制器装配阶段显式把 `GameView` 绑定给 `Runtime`

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView()
// 修改前功能: 只把 gameView 设成控制器的 view，没有显式把它注册成 runtime 的 render surface provider。
override func loadView() {
    view = gameView
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView()
// 修改前功能: macOS 侧只做 view 装配和 frameDriver.attach(to:)，没有把宿主 surface 绑定给 runtime。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView()
// 修改后功能: iOS 控制器在装配阶段把 gameView 同时注册为 render surface provider。
override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView()
// 修改后功能: macOS 控制器在绑定 frame driver 之前，同步把 gameView 注册为 render surface provider。
override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    frameDriver.attach(to: gameView)
}
```

变更说明：

- `ViewController` 继续保持装配职责，不承担渲染逻辑
- 但现在它明确完成了 `GameView -> Runtime` 的 surface 绑定

## 7. 本轮实际效果

阶段 7 完成后，runtime 的帧结构和宿主边界已经变成：

```text
# 路径: 阶段7帧结构说明 | 函数: 不适用
# 功能说明: 下面是本轮改动后 runtime 的帧内顺序和 render surface 来源。
GameView
-> currentRenderSurfaceSnapshot()
-> GameRuntime.onFrame(deltaTime:)
-> InputSystem.sampleFrame(consuming:)
-> RuntimeFrameContext
-> RuntimeFrameInputConsumer.processFrameInput(...)
-> EngineCore.update(...)
-> RuntimeFrameRenderer.renderFrame(...)
```

## 8. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, ReadLints, Stage7RuntimePipelineSmokeMain
# 功能说明: 下面是本轮阶段 7 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现本轮新增 lints
4. 额外执行了 stage7 runtime smoke，确认 render surface 快照能进入 runtime
5. 同一个 smoke 确认执行顺序为：inputConsumer -> engine.update -> renderer
```

```text
# 路径: macOS 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 7 修改后，macOS 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
RegisterWithLaunchServices /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
** BUILD SUCCEEDED **
```

```text
# 路径: iOS Simulator 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 7 修改后，iOS Simulator 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug-iphonesimulator/GameEngine_Ver_2.app
note: Disabling hardened runtime with ad-hoc codesigning. (in target 'GameEngine_Ver_2' from project 'GameEngine_Ver_2')
** BUILD SUCCEEDED **
```

```text
# 路径: 阶段7运行时管线 smoke 输出 | 函数: attachRenderSurfaceProvider(_:), addFrameInputConsumer(_:), addFrameRenderer(_:), onFrame(deltaTime:)
# 功能说明: 验证 render surface 快照已进入 runtime，并且帧内顺序是输入消费者 -> engine -> 渲染器。
2026-04-09 20:33:37.147 stage7_runtime_pipeline_smoke[18796:99336009] [GameRuntime] kind=lifecycle event=started state=running focus=focused pauseReason=none frame=0 acceptingInput=true surface={logicalSize=(320.0,180.0) pixelSize=(640.0,360.0) scale=2.00 safeArea=(top=12.0,left=8.0,bottom=6.0,right=8.0) visible=true}
2026-04-09 20:33:37.148 stage7_runtime_pipeline_smoke[18796:99336009] [GameRuntime] kind=frame state=running focus=focused pauseReason=none frame=1 dt=16.67ms pendingEvents=1 input={keysDown=[4] keysPressed=[4] keysReleased=[] mouseDown=[] mousePressed=[] mouseReleased=[] pointer=nil pointerDelta=(0.0,0.0) scrollDelta=(0.0,0.0) activeTouches=0 touchesBegan=[] touchesMoved=[] touchesEnded=[] touchesCancelled=[]}
2026-04-09 20:33:37.148 stage7_runtime_pipeline_smoke[18796:99336009] [GameRuntime] kind=lifecycle event=stopped state=stopped focus=focused pauseReason=none frame=1 acceptingInput=false surface={logicalSize=(320.0,180.0) pixelSize=(640.0,360.0) scale=2.00 safeArea=(top=12.0,left=8.0,bottom=6.0,right=8.0) visible=true}
inputConsumer frame=1 visible=true pixelWidth=640.0
engine.update frame=1
renderer frame=1 safeTop=12.0
```

```text
# 路径: 阶段7验证修正说明 | 函数: attachRenderSurfaceProvider(_:)
# 功能说明: 验证过程中发现 renderSurfaceProvider 如果使用 weak 引用，命令行 smoke 里的非视图 provider 会提前释放，导致 runtime 拿不到 surface 快照；最终代码已改为普通引用。
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: runtime smoke 期间临时创建了 .cursor/tmp/Stage7RuntimePipelineSmokeMain.swift 和 .cursor/tmp/stage7_runtime_pipeline_smoke，只用于命令行验证；验证完成后均已删除，没有保留在项目最终改动中。
```

## 9. 本轮结果

- `GameView` 现在已经正式承担“未来渲染宿主”的角色
- `GameRuntime` 已具备帧级前后置挂点，不需要再为了接虚拟控件语义层或渲染器重拆主循环
- 输入系统依然保持平台隔离，没有被 `View`、`UIKit`、`AppKit` 或渲染实现污染
