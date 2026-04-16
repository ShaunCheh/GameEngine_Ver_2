# 20260416_201248_stage2_scheme3_scene_chain_split

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 2：先拆场景链，再引入组合层”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、当前源码，以及本轮构建与诊断验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“场景链拆分 + 真实 `CombinedMetalFrameDrawer` 落地 + `macOS` 与 iOS `.uiView` 分支装配切换”，没有进入阶段 3 的 `VirtualControlsMetalRenderer` 拆分。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 2 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
```

## 1. `SceneMetalRenderer.swift` 从占位骨架升级为真实场景 renderer

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer 类型定义
// 修改前功能: 文件只是阶段 0/1 的占位骨架，还没有真正缓存场景帧，也没有接入 MetalComposableRenderer。
import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again. Stage 1 keeps the new
    // MetalComposableRenderer contract separate so this type can adopt it in
    // the real split without changing its final file boundary.
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer.renderFrame / encodePendingFrame / clearColor
// 修改后功能: 该类型正式承担场景快照缓存、clearColor 提供、viewport 裁剪和 TrianglePipeline 编码职责。
import CoreGraphics
import Foundation
import Metal

@MainActor
final class SceneMetalRenderer: MetalComposableRenderer {
    private struct PendingSceneMetalFrame {
        var frameIndex: UInt64
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private let trianglePipeline: TrianglePipeline
    private var pendingFrame: PendingSceneMetalFrame?

    init?(device: MTLDevice) {
        guard let trianglePipeline = TrianglePipeline(device: device) else {
            return nil
        }
        self.trianglePipeline = trianglePipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        pendingFrame = PendingSceneMetalFrame(
            frameIndex: context.frameIndex,
            renderFrameSnapshot: context.renderFrameSnapshot
        )
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
              let triangle = pendingFrame.renderFrameSnapshot?.triangle else {
            return
        }

        // 按 gameplay viewport 做裁剪，只把场景编码到当前场景区域。
        guard let sceneViewport = sceneViewport(in: envelope.viewportLayout),
              let clippedViewportRect = clippedViewportRect(
                  rectPxTopLeft: sceneViewport.rectPxTopLeft,
                  drawablePixelSize: envelope.drawablePixelSize
              ),
              let metalViewport = metalViewport(for: clippedViewportRect),
              let scissorRect = scissorRect(for: clippedViewportRect) else {
            return
        }

        encoder.setViewport(metalViewport)
        encoder.setScissorRect(scissorRect)
        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            into: encoder
        )
    }

    func clearColor(matching frameIndex: UInt64) -> RenderClearColor? {
        guard let pendingFrame, pendingFrame.frameIndex == frameIndex else {
            return nil
        }
        return pendingFrame.renderFrameSnapshot?.clearColor
    }
}
```

变更说明：

- 这一步把原先混在旧 `MetalRenderer` 里的场景缓存和三角形编码逻辑，正式挪到了独立的 `SceneMetalRenderer`。
- 当前 `SceneMetalRenderer` 只处理场景链，不接手虚拟手柄状态，也不碰 `present`。
- `clearColor(matching:)` 现在由场景 renderer 提供，后续组合层只负责把它写进 `renderPassDescriptor`。

## 2. `CombinedMetalFrameDrawer.swift` 从 typealias 升级为真实组合层

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 类型别名定义
// 修改前功能: 该文件还只是阶段 0/1 的名字占位，真正的缓存、encoder、present 路径仍在旧 MetalRenderer 中。
// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Stage 1 now fixes the composition
// contracts around that future split. Later stages replace this alias with a
// real combined drawer that orchestrates multiple MetalComposableRenderer
// instances.
typealias CombinedMetalFrameDrawer = MetalRenderer
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: CombinedMetalFrameDrawer.renderFrame / drawPendingFrame
// 修改后功能: 该类型正式承担公共 envelope 缓存、host-owned render pass 组装、调用 SceneMetalRenderer 编码以及最终 present。
import CoreGraphics
import Foundation
import Metal
import QuartzCore

@MainActor
final class CombinedMetalFrameDrawer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private struct PendingCombinedMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
    }

    private weak var drawScheduler: (any MetalDrawScheduling)?
    private let metalContext: MetalContext
    private let sceneRenderer: SceneMetalRenderer
    private var pendingFrame: PendingCombinedMetalFrame?

    init?(
        deviceProvider: any MetalDeviceProviding,
        drawScheduler: any MetalDrawScheduling,
        sceneRenderer: SceneMetalRenderer
    ) {
        guard let metalContext = MetalContext(device: deviceProvider.metalDevice) else {
            return nil
        }
        self.drawScheduler = drawScheduler
        self.metalContext = metalContext
        self.sceneRenderer = sceneRenderer
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingCombinedMetalFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportLayout: viewportLayout
        )
        drawScheduler?.requestDraw()
    }

    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        guard let pendingFrame else {
            return
        }
        self.pendingFrame = nil

        guard let drawablePixelSize = drawablePixelSize(from: renderTarget),
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        // clearColor 由场景 renderer 提供，组合层只负责写入 host-owned pass。
        let clearColor = sceneRenderer.clearColor(matching: pendingFrame.frameIndex) ?? .black
        let renderPassDescriptor = renderTarget.renderPassDescriptor
        guard let colorAttachment = renderPassDescriptor.colorAttachments[0] else {
            return
        }
        colorAttachment.loadAction = .clear
        colorAttachment.storeAction = .store
        colorAttachment.clearColor = MTLClearColor(
            red: clearColor.red,
            green: clearColor.green,
            blue: clearColor.blue,
            alpha: clearColor.alpha
        )

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        let envelope = CombinedMetalFrameEnvelope(
            frameIndex: pendingFrame.frameIndex,
            presentation: pendingFrame.presentation,
            viewportLayout: pendingFrame.viewportLayout,
            drawablePixelSize: drawablePixelSize,
            colorPixelFormat: renderTarget.colorPixelFormat
        )
        sceneRenderer.encodePendingFrame(matching: envelope, into: encoder)
        encoder.endEncoding()
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

变更说明：

- 这一步是阶段 2 的核心：`CombinedMetalFrameDrawer` 已经不再是 `typealias`，而是未来方案三组合层的第一版真实实现。
- 当前它只组合 `SceneMetalRenderer`，还没有接入 `VirtualControlsMetalRenderer`，这是阶段 2 刻意控制的范围。
- 本轮为了访问 `renderTarget.drawable.texture`，最终版本补了 `import QuartzCore`；这是编译验证中暴露出来并在同轮修正的依赖问题。

## 3. `iOSViewController.swift` 只把 `.uiView` 分支切到新 scene-only 链路

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改前功能: iOS 无论 `.metal` 还是 `.uiView`，都还是同一套 CombinedMetalFrameDrawer 占位名字 + 旧 MetalRenderer 实现。
private lazy var combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let combinedMetalFrameDrawer {
        combinedMetalFrameDrawer.setVirtualControlsOverlayEnabled(virtualControlsRenderMode == .metal)
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
    if let virtualControlsRenderer {
        runtime.addFrameRenderer(virtualControlsRenderer)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改后功能: 只有 `.uiView` 分支切到 `SceneMetalRenderer + CombinedMetalFrameDrawer`，`.metal` 分支仍保留旧 MetalRenderer。
private lazy var sceneMetalRenderer: SceneMetalRenderer? = {
    guard virtualControlsRenderMode == .uiView,
          let device = gameView.metalDevice else {
        return nil
    }
    return SceneMetalRenderer(device: device)
}()

private lazy var combinedMetalFrameDrawer: CombinedMetalFrameDrawer? = {
    guard let sceneMetalRenderer else {
        return nil
    }
    return CombinedMetalFrameDrawer(
        deviceProvider: gameView,
        drawScheduler: gameView,
        sceneRenderer: sceneMetalRenderer
    )
}()

private lazy var legacyMetalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)

    switch virtualControlsRenderMode {
    case .uiView:
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            if let virtualControlsRenderer {
                runtime.addFrameRenderer(virtualControlsRenderer)
            }
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        }
    case .metal:
        if let legacyMetalRenderer {
            legacyMetalRenderer.setVirtualControlsOverlayEnabled(true)
            gameView.metalFrameDrawer = legacyMetalRenderer
            runtime.addFrameRenderer(legacyMetalRenderer)
        }
    }
}
```

变更说明：

- 这一步有意把 iOS 拆成两条链：
  - `.uiView`：先切到新 scene-only 方案三链路
  - `.metal`：继续用旧 `MetalRenderer`
- 这样阶段 2 就不会提前把 Metal 手柄链一起拖进来，符合计划里“先拆场景链”的边界。

## 4. `macOSViewController.swift` 整体切到新 scene-only 方案三链路

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改前功能: macOS 仍然直接依赖 CombinedMetalFrameDrawer 占位名字，对应的真实实现其实还是旧 MetalRenderer。
private lazy var combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let combinedMetalFrameDrawer {
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
    frameDriver.attach(to: gameView)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改后功能: macOS 正式切到 `SceneMetalRenderer + CombinedMetalFrameDrawer` 场景链，不再依赖旧 MetalRenderer。
private lazy var sceneMetalRenderer = gameView.metalDevice.flatMap { device in
    SceneMetalRenderer(device: device)
}

private lazy var combinedMetalFrameDrawer = sceneMetalRenderer.flatMap { sceneMetalRenderer in
    CombinedMetalFrameDrawer(
        deviceProvider: gameView,
        drawScheduler: gameView,
        sceneRenderer: sceneMetalRenderer
    )
}

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let sceneMetalRenderer, let combinedMetalFrameDrawer {
        runtime.addFrameRenderer(sceneMetalRenderer)
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
    frameDriver.attach(to: gameView)
}
```

变更说明：

- 这一步让 `macOS` 成为第一个完整切到阶段 2 新链路的平台入口。
- 它现在明确采用“先缓存 `SceneMetalRenderer`，再由 `CombinedMetalFrameDrawer` 请求 draw 和 present”的结构。

## 5. 本轮没有进入的内容

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer 类型定义
// 说明: 本轮没有把虚拟手柄 Metal 链拆到独立 renderer。
// 说明: 阶段 3 才会把 virtualControls 缓存和 VirtualControlsMetalPipeline.encode(...) 迁过来。

// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: MetalRenderer 类型定义
// 说明: 本轮没有删除旧 MetalRenderer。
// 说明: iOS `.metal` 分支仍然刻意保留旧路径，作为阶段 2 的过渡实现。
```

说明：

- 这条记录很关键，因为它解释了为什么 `iOSViewController` 里同时出现了 `legacyMetalRenderer` 和新组合层。
- 当前这样做不是回退，而是阶段 2 的边界控制：先证明 scene-only 方案三链路成立，再在阶段 3 继续拆手柄链。

## 结果总结

- `SceneMetalRenderer` 已经不再是占位骨架，而是正式的场景 renderer。
- `CombinedMetalFrameDrawer` 已经从类型别名变成真实组合层。
- `macOS` 已完整切到新的 scene-only 方案三链路。
- iOS 只有 `.uiView` 分支切到新链路，`.metal` 分支继续走旧 `MetalRenderer`，符合阶段 2 目标。

## 验证结果

```bash
# 文件路径: 工程构建验证（首次 macOS 编译）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 2 初次编译时暴露出 CombinedMetalFrameDrawer.swift 缺少 QuartzCore 导入的问题。
# 结果: BUILD FAILED，错误定位为访问 renderTarget.drawable.texture 时缺少 QuartzCore。
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 文件导入区
// 功能说明: 为支持 CAMetalDrawable.texture 访问，本轮补入 QuartzCore 依赖。
import CoreGraphics
import Foundation
import Metal
import QuartzCore
```

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 修正导入后重新验证 iOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 修正导入后重新验证 macOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮新增实现和装配切换是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```
