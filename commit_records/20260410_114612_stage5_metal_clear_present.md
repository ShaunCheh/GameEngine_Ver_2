# 20260410_114612_stage5_metal_clear_present

## 记录范围

- 本文件如实记录“实施阶段 5”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short -- ...`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是先打通 `GameRuntime -> MetalRenderer -> currentRenderPassDescriptor/currentDrawable -> present` 的清屏链路，不提前绘制三角形几何。
- 这次修改没有增加 shader 文件，没有创建 render pipeline state，也没有开始提交三角形 draw call。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
- 新增文件：
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"
# 功能说明: 下面是生成本记录前，与阶段 5 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
```

## 1. 新增 `MetalContext` 和跨平台 render target 提供协议

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 5 之前没有独立的 Metal 上下文，也没有统一的 render target 提供协议来隔离 renderer 和具体 GameView 类型。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift | 函数: init(device:), currentMetalRenderTarget()
// 修改后功能: 新增 MetalContext、MetalRenderTarget 和 MetalRenderTargetProviding，统一承载 MTLDevice、MTLCommandQueue 与宿主 surface 的 render target 访问边界。
import Foundation
import Metal
import MetalKit
import QuartzCore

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

@MainActor
final class MetalContext {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue

    init?(device: MTLDevice?) {
        guard let device = device ?? MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
    }
}
```

变更说明：

- `MetalContext` 统一封装 `MTLDevice + MTLCommandQueue`，后续 renderer 不需要在多个地方重复初始化。
- `MetalRenderTargetProviding` 把 renderer 与具体 `iOSGameView` / `macOSGameView` 解耦，宿主只需要按协议暴露当前 render target。
- `MetalRenderTarget` 收口了当前阶段真正需要的 3 个对象：`renderPassDescriptor`、`drawable`、`colorPixelFormat`。

## 2. 真正实现 `MetalRenderer`，先打通 clear pass 与 present

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: renderFrame(_:)
// 修改前功能: MetalRenderer 只是 RuntimeFramePipeline.swift 里的占位骨架，不会访问 Metal 设备、render target 或 present。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    func renderFrame(_ context: RuntimeFrameContext) {
        let _ = context.presentation
        let _ = context.viewportLayout
        let _ = context.renderFrameSnapshot
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: init(renderTargetProvider:), renderFrame(_:)
// 修改后功能: MetalRenderer 现在会读取当前 render target、配置 clearColor、按 viewport 设置 viewport/scissor，并提交 command buffer 与 present。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    private weak var renderTargetProvider: (any MetalRenderTargetProviding)?
    private let metalContext: MetalContext

    init?(renderTargetProvider: any MetalRenderTargetProviding) {
        guard let metalContext = MetalContext(device: renderTargetProvider.metalDevice) else {
            return nil
        }

        self.renderTargetProvider = renderTargetProvider
        self.metalContext = metalContext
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

        let clearColor = context.renderFrameSnapshot?.clearColor ?? .black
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

        encoder.label = "MetalRenderer.ClearPass"
        // 当前阶段只打通清屏链路，但仍按 viewport 布局设置 viewport/scissor，避免后面推倒重来。
        for viewport in viewportLayout.viewports {
            // ... 省略中间辅助函数调用 ...
        }
        encoder.endEncoding()

        commandBuffer.label = "MetalRenderer.CommandBuffer"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

同时，本轮还新增了 viewport/scissor 的辅助计算：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: metalViewport(for:drawablePixelSize:), scissorRect(for:drawablePixelSize:)
// 修改后功能: 按当前 viewport 布局和 drawable 尺寸生成 MTLViewport 与 MTLScissorRect，并对越界矩形做裁剪。
private func metalViewport(
    for rectPxTopLeft: CGRect,
    drawablePixelSize: CGSize
) -> MTLViewport? {
    let clippedRect = clippedViewportRect(
        rectPxTopLeft: rectPxTopLeft,
        drawablePixelSize: drawablePixelSize
    )
    guard clippedRect.width > 0, clippedRect.height > 0 else {
        return nil
    }

    let metalY = Double(drawablePixelSize.height - clippedRect.maxY)
    return MTLViewport(
        originX: Double(clippedRect.origin.x),
        originY: metalY,
        width: Double(clippedRect.width),
        height: Double(clippedRect.height),
        znear: 0,
        zfar: 1
    )
}

private func scissorRect(
    for rectPxTopLeft: CGRect,
    drawablePixelSize: CGSize
) -> MTLScissorRect? {
    let clippedRect = clippedViewportRect(
        rectPxTopLeft: rectPxTopLeft,
        drawablePixelSize: drawablePixelSize
    ).integral
    guard clippedRect.width > 0, clippedRect.height > 0 else {
        return nil
    }

    let originX = max(clippedRect.origin.x.rounded(.down), 0)
    let originY = max(clippedRect.origin.y.rounded(.down), 0)
    let width = max(clippedRect.width.rounded(.down), 0)
    let height = max(clippedRect.height.rounded(.down), 0)

    return MTLScissorRect(
        x: Int(originX),
        y: Int(originY),
        width: Int(width),
        height: Int(height)
    )
}
```

变更说明：

- `MetalRenderer` 已经从占位类升级成真正的 `RuntimeFrameRenderer`。
- 清屏颜色优先取 `context.renderFrameSnapshot?.clearColor`，如果没有快照则回退到 `.black`。
- 本轮虽然还没画三角形，但已经按 `viewportLayout` 设置 `MTLViewport` 和 `MTLScissorRect`，说明显示链路不会在阶段 6 再被推翻。
- 本轮实现里还顺手修正了 `MTLScissorRect` 参数类型兼容问题，最终使用 `Int` 与当前 SDK 对齐。

## 3. `GameView` 新增 render target 访问边界

### 3.1 iOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改前功能: iOSGameView 只承担输入宿主和 renderSurface 快照职责，renderer 无法通过统一协议访问 currentRenderPassDescriptor 与 currentDrawable。
import MetalKit
import UIKit

final class iOSGameView: MTKView, RenderSurfaceProviding {
    // ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: metalDevice, currentMetalRenderTarget()
// 修改后功能: iOSGameView 现在同时实现 MetalRenderTargetProviding，向 renderer 暴露 metalDevice、currentRenderPassDescriptor 与 currentDrawable。
import MetalKit
import QuartzCore
import UIKit

final class iOSGameView: MTKView, RenderSurfaceProviding, MetalRenderTargetProviding {
    // ...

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

### 3.2 macOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改前功能: macOSGameView 同样还没有统一的 render target 导出接口，renderer 无法通过平台无关协议拿到 drawable 和 render pass descriptor。
import AppKit
import MetalKit

final class macOSGameView: MTKView, RenderSurfaceProviding {
    // ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: metalDevice, currentMetalRenderTarget()
// 修改后功能: macOSGameView 同样实现 MetalRenderTargetProviding，让桌面宿主也能通过统一边界给 renderer 提供当前 render target。
import AppKit
import MetalKit
import QuartzCore

final class macOSGameView: MTKView, RenderSurfaceProviding, MetalRenderTargetProviding {
    // ...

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

变更说明：

- 两侧宿主都新增了统一的 render target 协议实现。
- 这样 `MetalRenderer` 不需要知道具体是 `iOSGameView` 还是 `macOSGameView`，只依赖 `MetalRenderTargetProviding`。
- 输入、焦点、`RenderSurfaceProviding` 与生命周期相关逻辑都未被删除，说明宿主职责是在扩展，不是替换。

## 4. 平台装配层接入真正的 `MetalRenderer`

### 4.1 iOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, loadView()
// 修改前功能: iOS 侧只注册了 VirtualControlsRenderer，MetalRenderer 还未接入 runtime。
final class iOSViewController: UIViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private let virtualControlsOverlayView = VirtualControlsOverlayView()
    private lazy var virtualControlsRenderer = VirtualControlsRenderer(overlayView: virtualControlsOverlayView)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        runtime.addFrameRenderer(virtualControlsRenderer)
        installVirtualControlsOverlay()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, loadView()
// 修改后功能: iOS 宿主在装配阶段创建 MetalRenderer，并把它注册进 runtime 的 frame renderers 链路。
final class iOSViewController: UIViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var metalRenderer = MetalRenderer(renderTargetProvider: gameView)
    private let virtualControlsOverlayView = VirtualControlsOverlayView()
    private lazy var virtualControlsRenderer = VirtualControlsRenderer(overlayView: virtualControlsOverlayView)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        if let metalRenderer {
            runtime.addFrameRenderer(metalRenderer)
        }
        runtime.addFrameRenderer(virtualControlsRenderer)
        installVirtualControlsOverlay()
    }
}
```

### 4.2 macOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义, loadView()
// 修改前功能: macOS 侧也还没有把 MetalRenderer 注册进 runtime。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = macOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        frameDriver.attach(to: gameView)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义, loadView()
// 修改后功能: macOS 宿主同样在装配阶段创建 MetalRenderer，并接入 runtime 的 frame renderers 链路。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = macOSGameView(runtime: runtime)
    private lazy var metalRenderer = MetalRenderer(renderTargetProvider: gameView)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        if let metalRenderer {
            runtime.addFrameRenderer(metalRenderer)
        }
        frameDriver.attach(to: gameView)
    }
}
```

变更说明：

- 两个平台宿主都已经把真正的 `MetalRenderer` 接入 `runtime.addFrameRenderer(...)`。
- iOS 侧仍保留 `VirtualControlsRenderer`，所以 overlay 逻辑没有被清屏链路替代。
- 这样阶段 5 的真实运行路径已经形成：`GameRuntime -> MetalRenderer -> GameView.currentMetalRenderTarget() -> present`。

## 5. `RuntimeFramePipeline` 删除旧的占位 `MetalRenderer`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: renderFrame(_:)
// 修改前功能: RuntimeFramePipeline 内还保留着一个占位 MetalRenderer，和新的正式实现存在职责重叠。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    func renderFrame(_ context: RuntimeFrameContext) {
        let _ = context.presentation
        let _ = context.viewportLayout
        let _ = context.renderFrameSnapshot
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（RuntimeFrameRenderer）
// 修改后功能: RuntimeFramePipeline 只保留协议定义和上下文模型，正式 MetalRenderer 已迁移到 Runtime/Rendering/Metal 目录下。
@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

变更说明：

- 这一步避免了“占位实现”和“正式实现”同名并存。
- `RuntimeFramePipeline` 的职责继续收敛到“帧上下文 + 协议”，符合前面几个阶段的拆分方向。

## 6. 与阶段 5 相关但本轮实际没有改动的部分

- `GameRuntime.swift`、`TriangleDemoEngine.swift`、`RenderFrameSnapshot.swift` 本轮没有新增逻辑，继续沿用阶段 4 的结构。
- 没有增加 `.metal` shader 文件。
- 没有创建 `MTLRenderPipelineState`，所以本轮仍然只做 clear pass，不会绘制三角形几何。

## 7. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(MetalContext.swift, MetalRenderer.swift, RuntimeFramePipeline.swift, iOSGameView.swift, macOSGameView.swift, iOSViewController.swift, macOSViewController.swift)
# 功能说明: 检查阶段 5 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS app target 在接入 MetalRenderer 清屏与 present 链路后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在接入 MetalRenderer 清屏与 present 链路后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 5 的核心目标：打通 `GameRuntime -> MetalRenderer -> currentDrawable -> present` 的清屏链路。
- 当前 renderer 已经能消费 `presentation`、`viewportLayout` 和 `renderFrameSnapshot.clearColor`，但还没有开始画三角形几何。
- 阶段 6 以后可以在不推翻现有链路的前提下，直接补 shader、pipeline 和 draw call。
