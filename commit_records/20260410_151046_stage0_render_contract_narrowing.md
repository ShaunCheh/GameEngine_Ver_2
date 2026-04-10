# 20260410_151046_stage0_render_contract_narrowing

## 记录范围

- 本文件如实记录“`@.cursor/plans/metal呈现链修复_46649272.plan.md` 的阶段 0”实施后，本轮工作区中的代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、新建文件的 `/dev/null -> file` 对比、修改后的源码，以及本轮验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段的目标是从 API 形状上收窄渲染宿主能力，先把“任意时刻可取 drawable”的公开误用路径关掉，并把 `MetalRenderer` 拆成“缓存快照”和“消费当前 render target”两段职责。
- 本阶段还没有把 `MTKView.draw(in:)` 变成唯一的 onscreen 绘制入口；那一步仍然留给阶段 1。当前只是先把公开能力收窄，并把后续接管所需的接口形状搭好。

## 当前改动概览

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift" "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"
# 功能说明: 下面是生成本记录前，与阶段 0 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift
```

## 1. 新增 `MetalHostContracts.swift`，把宿主能力拆成窄协议

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift | 函数: 不适用（新文件）
// 修改前功能: 文件不存在，renderer 与宿主视图之间还没有按能力拆开的显式协议。
// 修改前状态: 设备获取、draw request、drawable/render target 获取都还混在旧接口语义里。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift | 函数: 不适用（协议定义）
// 修改后功能: 新增三个窄协议，只分别暴露“设备提供”“请求绘制”“消费当前 render target”三种能力。
import Metal

/// Exposes only the Metal device needed to create pipelines and command queues.
/// This contract is intentionally narrow so renderers cannot also reach into a
/// host view and fetch drawables at arbitrary times.
@MainActor
protocol MetalDeviceProviding: AnyObject {
    var metalDevice: MTLDevice? { get }
}

/// Lets a renderer ask the host for a redraw without implying that a drawable
/// is available right now. Hosts stay in charge of when a real draw pass starts.
@MainActor
protocol MetalDrawScheduling: AnyObject {
    func requestDraw()
}

/// Accepts a host-owned render target for a single onscreen submission.
/// Implementations must not cache the drawable or assume they can present it
/// more than once.
@MainActor
protocol MetalFrameDrawing: AnyObject {
    func drawPendingFrame(to renderTarget: MetalRenderTarget)
}
```

变更说明：

- 这里不是简单改访问权限，而是直接通过参数类型和协议能力做“能力分拆”。
- `MetalRenderer` 后续只需要 `MetalDeviceProviding + MetalDrawScheduling` 即可初始化，不能再通过接口形状拿到宿主整对象的“大能力”。
- `MetalFrameDrawing` 反过来让宿主视图只把“当前这一帧可用的 render target”交给 renderer，而不是让 renderer 自己去宿主里拿 drawable。

## 2. `MetalContext.swift` 删除旧的大协议，只保留 `MetalRenderTarget` 数据结构

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift | 函数: 不适用（结构体 / 协议定义）
// 修改前功能: 旧协议同时暴露 metalDevice 和 currentMetalRenderTarget()，允许调用方在任意时刻从宿主取当前 drawable。
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalRenderTargetProviding: AnyObject {
    var metalDevice: MTLDevice? { get }
    func currentMetalRenderTarget() -> MetalRenderTarget?
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift | 函数: 不适用（结构体定义）
// 修改后功能: 旧的大协议已移除；MetalRenderTarget 只作为“当前宿主 draw 周期内有效”的数据承载类型继续保留。
import Foundation
import Metal
import MetalKit
import QuartzCore

/// Wraps a host-owned render target that is valid for one onscreen submission.
/// Callers must not cache the drawable across frames or try to present it more
/// than once.
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
}
```

变更说明：

- 危险能力 `currentMetalRenderTarget()` 不再作为公开协议的一部分存在。
- `MetalRenderTarget` 本身没有被删，因为阶段 0 之后的正式 draw path 仍然需要一个承载 `renderPassDescriptor + drawable + pixelFormat` 的值类型。
- 注释明确了它的生命周期边界，避免后续维护时把它误当成可缓存资源句柄。

## 3. `RuntimeFramePipeline.swift` 收紧 `RuntimeFrameRenderer` 的职责注释

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameRenderer.renderFrame(_:)
// 修改前功能: 只说明“engine update 后 renderer 可以消费最新帧状态”，但没有把 drawable 生命周期边界写清楚。
@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameRenderer.renderFrame(_:)
// 修改后功能: 明确 renderFrame(_:) 只是提交快照，不是获取 drawable 或 present 的入口。
@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update so renderers can consume the latest frame state.
    // Surface-backed renderers should treat this as a snapshot submission point,
    // not as permission to fetch drawables or present directly. Host views own
    // drawable lifetime and must start the real onscreen draw pass themselves.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

变更说明：

- 这一步没有改协议方法名，也没有引入新的 runtime 抽象层。
- 改动重点是把边界写进注释，让 `GameRuntime -> RuntimeFrameRenderer` 这条链只承担“提交最新帧快照”的职责。

## 4. `MetalRenderer.swift` 拆成“缓存快照”和“消费当前 render target”两段职责

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: init(renderTargetProvider:), renderFrame(_:)
// 修改前功能: MetalRenderer 持有宿主的大协议，并在 renderFrame(_:) 内直接 currentMetalRenderTarget()、makeCommandBuffer()、encode、present。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    private weak var renderTargetProvider: (any MetalRenderTargetProviding)?
    private let metalContext: MetalContext
    private let trianglePipeline: TrianglePipeline

    init?(renderTargetProvider: any MetalRenderTargetProviding) {
        guard let metalContext = MetalContext(device: renderTargetProvider.metalDevice),
              let trianglePipeline = TrianglePipeline(device: metalContext.device) else {
            return nil
        }

        self.renderTargetProvider = renderTargetProvider
        self.metalContext = metalContext
        self.trianglePipeline = trianglePipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let renderTargetProvider,
              let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty,
              let renderTarget = renderTargetProvider.currentMetalRenderTarget(),
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        // ... 后续直接编码并 present 当前 drawable ...
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: init(deviceProvider:drawScheduler:), renderFrame(_:), drawPendingFrame(to:)
// 修改后功能: renderFrame(_:) 只缓存最新快照并 requestDraw()；真正的 encode/present 被收口到 drawPendingFrame(to:)。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer, MetalFrameDrawing {
    private struct PendingMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private weak var drawScheduler: (any MetalDrawScheduling)?
    private let metalContext: MetalContext
    private let trianglePipeline: TrianglePipeline
    private var pendingFrame: PendingMetalFrame?

    init?(
        deviceProvider: any MetalDeviceProviding,
        drawScheduler: any MetalDrawScheduling
    ) {
        guard let metalContext = MetalContext(device: deviceProvider.metalDevice),
              let trianglePipeline = TrianglePipeline(device: metalContext.device) else {
            return nil
        }

        self.drawScheduler = drawScheduler
        self.metalContext = metalContext
        self.trianglePipeline = trianglePipeline
    }

    /// Caches the latest frame snapshot and asks the host view to schedule a draw.
    /// This method intentionally does not touch drawables or present anything,
    /// so runtime code cannot bypass the host-controlled `MTKView` lifecycle.
    func renderFrame(_ context: RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingMetalFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportLayout: viewportLayout,
            renderFrameSnapshot: context.renderFrameSnapshot
        )

        drawScheduler?.requestDraw()
    }

    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh `MetalRenderTarget` that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one.
    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        guard let pendingFrame,
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        let clearColor = pendingFrame.renderFrameSnapshot?.clearColor ?? .black
        let triangle = pendingFrame.renderFrameSnapshot?.triangle
        let drawablePixelSize = pendingFrame.presentation.resolvedDrawablePixelSize

        // ... 后续 encode 流程保持原有 Metal 绘制逻辑，只是输入来源从 context 改成 pendingFrame ...

        commandBuffer.label = "MetalRenderer.CommandBuffer.\(pendingFrame.frameIndex)"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

变更说明：

- `MetalRenderer` 不再持有 `renderTargetProvider`，因此类型层面已经不能主动去宿主里取 drawable。
- `renderFrame(_:)` 的输入仍然是 `RuntimeFrameContext`，所以 `GameRuntime` 这条主链没有被塞回任何 Metal 细节。
- `drawPendingFrame(to:)` 只接受宿主交来的当前 render target，后续阶段 1 可以继续把这个调用放进 `MTKView.draw(in:)`，而不必再推翻这次改的签名。

## 5. `iOSGameView.swift` 从“大接口宿主”改成“设备提供 + draw request 宿主”

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentMetalRenderTarget()
// 修改前功能: iOSGameView 对外实现 MetalRenderTargetProviding，外部代码可以直接拿到 currentDrawable/currentRenderPassDescriptor。
final class iOSGameView: MTKView, RenderSurfaceProviding, MetalRenderTargetProviding {
    weak var runtime: GameRuntime?

    var metalDevice: MTLDevice? {
        device
    }

    func currentMetalRenderTarget() -> MetalRenderTarget? {
        guard let currentDrawable, let currentRenderPassDescriptor else {
            return nil
        }

        return MetalRenderTarget(
            renderPassDescriptor: currentRenderPassDescriptor,
            drawable: currentDrawable,
            colorPixelFormat: colorPixelFormat
        )
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: requestDraw(), makeCurrentRenderTarget()
// 修改后功能: iOSGameView 对外只暴露 metalDevice 和 requestDraw()；render target 构造被收进私有 helper。
final class iOSGameView: MTKView, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    weak var runtime: GameRuntime?
    weak var metalFrameDrawer: (any MetalFrameDrawing)?

    var metalDevice: MTLDevice? {
        device
    }

    /// Requests one host-owned draw attempt for the latest cached frame.
    /// This is intentionally only a scheduling entry point; callers must not
    /// assume a drawable exists yet or bypass the host with their own lookup.
    func requestDraw() {
        guard window != nil,
              !isHidden,
              alpha > 0,
              bounds.width > 0,
              bounds.height > 0,
              let renderTarget = makeCurrentRenderTarget() else {
            return
        }

        metalFrameDrawer?.drawPendingFrame(to: renderTarget)
    }

    /// Returns a render target owned by the current host draw request.
    /// Keep this helper private so runtime code cannot fetch drawables directly,
    /// cache them across frames, or touch them again after `present`.
    private func makeCurrentRenderTarget() -> MetalRenderTarget? {
        guard let currentDrawable, let currentRenderPassDescriptor else {
            return nil
        }

        return MetalRenderTarget(
            renderPassDescriptor: currentRenderPassDescriptor,
            drawable: currentDrawable,
            colorPixelFormat: colorPixelFormat
        )
    }
}
```

变更说明：

- 这一步已经把“外部任意调用 `currentMetalRenderTarget()`”的通道关掉。
- 但阶段 0 仍然是由 `requestDraw()` 内部直接尝试构造当前 target；真正迁移到 `draw(in:)` 由宿主回调触发，会在阶段 1 完成。

## 6. `macOSGameView.swift` 同步收窄宿主暴露面

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: currentMetalRenderTarget()
// 修改前功能: macOSGameView 与 iOS 版本一样，对外暴露了可随时读取当前 drawable 的宿主能力。
final class macOSGameView: MTKView, RenderSurfaceProviding, MetalRenderTargetProviding {
    weak var runtime: GameRuntime?

    var metalDevice: MTLDevice? {
        device
    }

    func currentMetalRenderTarget() -> MetalRenderTarget? {
        guard let currentDrawable, let currentRenderPassDescriptor else {
            return nil
        }

        return MetalRenderTarget(
            renderPassDescriptor: currentRenderPassDescriptor,
            drawable: currentDrawable,
            colorPixelFormat: colorPixelFormat
        )
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), makeCurrentRenderTarget()
// 修改后功能: macOSGameView 与 iOS 版本对齐，只对外暴露窄能力，并把 render target 构造留在私有 helper 内。
final class macOSGameView: MTKView, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    weak var runtime: GameRuntime?
    weak var metalFrameDrawer: (any MetalFrameDrawing)?

    var metalDevice: MTLDevice? {
        device
    }

    /// Requests one host-owned draw attempt for the latest cached frame.
    /// This is intentionally only a scheduling entry point; callers must not
    /// assume a drawable exists yet or bypass the host with their own lookup.
    func requestDraw() {
        guard window != nil,
              !isHidden,
              bounds.width > 0,
              bounds.height > 0,
              let renderTarget = makeCurrentRenderTarget() else {
            return
        }

        metalFrameDrawer?.drawPendingFrame(to: renderTarget)
    }

    /// Returns a render target owned by the current host draw request.
    /// Keep this helper private so runtime code cannot fetch drawables directly,
    /// cache them across frames, or touch them again after `present`.
    private func makeCurrentRenderTarget() -> MetalRenderTarget? {
        guard let currentDrawable, let currentRenderPassDescriptor else {
            return nil
        }

        return MetalRenderTarget(
            renderPassDescriptor: currentRenderPassDescriptor,
            drawable: currentDrawable,
            colorPixelFormat: colorPixelFormat
        )
    }
}
```

变更说明：

- iOS / macOS 两个宿主视图在阶段 0 已经统一到同一套窄协议模型。
- 后续阶段 1 在两端接管 `MTKViewDelegate` 时，可以沿着同样的职责边界继续前进。

## 7. 两个平台的 `ViewController` 按新接口重新装配

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView()
// 修改前功能: iOS 端直接把 gameView 作为 renderTargetProvider 注入 MetalRenderer。
private lazy var gameView = iOSGameView(runtime: runtime)
private lazy var metalRenderer = MetalRenderer(renderTargetProvider: gameView)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        runtime.addFrameRenderer(metalRenderer)
    }
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView()
// 修改前功能: macOS 端也把 gameView 作为 renderTargetProvider 注入 MetalRenderer。
private lazy var gameView = macOSGameView(runtime: runtime)
private lazy var metalRenderer = MetalRenderer(renderTargetProvider: gameView)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let metalRenderer {
        runtime.addFrameRenderer(metalRenderer)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView()
// 修改后功能: iOS 端改为注入 deviceProvider + drawScheduler，并把 MetalFrameDrawing 反向挂回 gameView。
private lazy var gameView = iOSGameView(runtime: runtime)
private lazy var metalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
}
```

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: loadView()
// 修改后功能: macOS 端与 iOS 端保持同一装配模式，避免平台间继续分叉出不同的 drawable 获取路径。
private lazy var gameView = macOSGameView(runtime: runtime)
private lazy var metalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let metalRenderer {
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
}
```

变更说明：

- 这一步把装配关系改成了“宿主给 renderer 提供设备和 draw request 能力，renderer 反过来给宿主提供 drawPendingFrame(to:) 能力”。
- `GameRuntime` 依旧只看到 `RuntimeFrameRenderer`，没有被迫感知任何 `MetalRenderTarget` 细节。

## 8. 本轮验证结果

```bash
# 路径: 工作区验证 | 函数: ReadLints、xcodebuild
# 功能说明: 下面记录的是本轮阶段 0 改动完成后执行过的验证结果摘要。
ReadLints(paths: [
  "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift",
  "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift",
  "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift",
  "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift",
  "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift",
  "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"
]) -> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
-> BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
-> BUILD SUCCEEDED
```

## 9. 阶段 0 完成后的真实状态

- 公开 API 层面已经不再存在 `currentMetalRenderTarget()` 这类“任意时刻可取当前 drawable”的能力。
- `MetalRenderer` 的职责已经拆开，为阶段 1 的 `MTKView.draw(in:)` 正式接管铺平了签名和装配关系。
- 但阶段 0 还没有从根上把 onscreen drawable 生命周期完全锁进 `MTKViewDelegate`；当前 `GameView.requestDraw()` 仍然会在宿主内部尝试构造一次当前 `MetalRenderTarget`。因此，这一阶段解决的是“接口形状错位”和“误用能力暴露过大”，不是完整终局修复。
