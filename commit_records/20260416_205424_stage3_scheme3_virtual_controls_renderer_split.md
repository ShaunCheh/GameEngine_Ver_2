# 20260416_205424_stage3_scheme3_virtual_controls_renderer_split

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 3：拆出 Metal 虚拟手柄 renderer”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、当前源码，以及本轮构建与诊断验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“`VirtualControlsMetalRenderer` 落地 + `VirtualControlsMetalPipeline` 收敛为纯 helper + 旧 `MetalRenderer` 过渡期委托新手柄 renderer + `CombinedMetalFrameDrawer` 预留 overlay 组合接口”，没有进入阶段 4 的 iOS 装配总切换。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 3 直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
```

## 1. `VirtualControlsMetalRenderer.swift` 从占位骨架升级为真实手柄 renderer

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer 类型定义
// 修改前功能: 文件仍然只是阶段 0/1 的占位骨架，还没有真正缓存 virtualControls，也没有接入 MetalComposableRenderer。
import Foundation

@MainActor
final class VirtualControlsMetalRenderer {
    // Stage 0 reserves the final virtual-controls renderer ownership point so
    // later stages can move virtualControls caching and Metal overlay encoding
    // here without renaming files or platform assembly again. Stage 1 keeps
    // the MetalComposableRenderer contract separate so this type can adopt it
    // during the real split without changing its final file boundary.
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer.renderFrame / encodePendingFrame
// 修改后功能: 该类型正式承担虚拟手柄 pending 数据缓存与 Metal overlay 编码职责，但仍不接触 drawable 或 present。
import Foundation
import Metal

@MainActor
final class VirtualControlsMetalRenderer: MetalComposableRenderer {
    private struct PendingVirtualControlsMetalFrame {
        var frameIndex: UInt64
        var virtualControls: VirtualControlsState
    }

    private let virtualControlsMetalPipeline: VirtualControlsMetalPipeline
    private var pendingFrame: PendingVirtualControlsMetalFrame?

    init?(device: MTLDevice) {
        guard let virtualControlsMetalPipeline = VirtualControlsMetalPipeline(device: device) else {
            return nil
        }
        self.virtualControlsMetalPipeline = virtualControlsMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingVirtualControlsMetalFrame(
            frameIndex: context.frameIndex,
            virtualControls: context.virtualControls ?? .disabled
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
              pendingFrame.frameIndex == envelope.frameIndex else {
            return
        }

        virtualControlsMetalPipeline.encode(
            virtualControls: pendingFrame.virtualControls,
            presentation: envelope.presentation,
            colorPixelFormat: envelope.colorPixelFormat,
            into: encoder
        )
    }
}
```

变更说明：

- 这一步把原先混在旧 `MetalRenderer` 里的 `virtualControls` 缓存和手柄编码入口，正式迁到了独立的 `VirtualControlsMetalRenderer`。
- `VirtualControlsMetalRenderer` 现在和 `SceneMetalRenderer` 一样，遵循 `MetalComposableRenderer` 契约，只做缓存和 encode，不碰 `commandBuffer`、`drawable` 或 `present`。
- `VirtualControlsState` 仍然通过 `RuntimeFrameContext.virtualControls` 进入渲染链，没有回流进 `RenderFrameSnapshot`。

## 2. `VirtualControlsMetalPipeline.swift` 去掉装配期开关，收敛为纯 encode helper

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: 属性定义 + setEnabled / encode
// 修改前功能: pipeline 自己持有 isEnabled 开关，并由外部通过 setEnabled(_) 控制是否参与手柄绘制。
@MainActor
final class VirtualControlsMetalPipeline {
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var isEnabled = false

    func setEnabled(_ isEnabled: Bool) {
        self.isEnabled = isEnabled
    }

    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard isEnabled,
              virtualControls.isEnabled,
              let layout = virtualControls.layout else {
            return
        }
        // ... 继续执行真正的手柄 GPU 编码
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: encode
// 修改后功能: pipeline 不再持有启用开关，是否参与绘制改由是否注册 VirtualControlsMetalRenderer 决定；本文件只保留纯 encode 职责。
@MainActor
final class VirtualControlsMetalPipeline {
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard virtualControls.isEnabled,
              let layout = virtualControls.layout,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0 else {
            return
        }

        // 进入真正的手柄 GPU 编码流程，不再夹带装配期开关判断。
        encoder.setViewport(fullSurfaceViewport(from: presentation)!)
        encoder.setScissorRect(fullSurfaceScissorRect(from: presentation)!)
        // ... 继续执行摇杆、按钮和 glyph 的编码
    }
}
```

变更说明：

- `isEnabled` 和 `setEnabled(_:)` 已被移除，说明“要不要画手柄”这件事不再藏在 GPU helper 里。
- 这一步把开关语义从 pipeline 内部提升回 renderer / 装配层，和方案三的职责边界一致。
- 当前 `VirtualControlsMetalPipeline` 的职责已经收敛为“只要收到有效状态就编码”。

## 3. `MetalRenderer.swift` 改成过渡期委托新手柄 renderer

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: PendingMetalFrame / setVirtualControlsOverlayEnabled / drawPendingFrame
// 修改前功能: 旧 MetalRenderer 同时持有场景缓存和手柄缓存，直接操作 VirtualControlsMetalPipeline 的开关，并在同一 pass 内直接调用 pipeline.encode(...)。
private struct PendingMetalFrame {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var renderFrameSnapshot: RenderFrameSnapshot?
    var virtualControls: VirtualControlsState
}

private let virtualControlsMetalPipeline: VirtualControlsMetalPipeline

func setVirtualControlsOverlayEnabled(_ isEnabled: Bool) {
    virtualControlsMetalPipeline.setEnabled(isEnabled)
}

func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    // ... 场景编码
    virtualControlsMetalPipeline.encode(
        virtualControls: pendingFrame.virtualControls,
        presentation: pendingFrame.presentation,
        colorPixelFormat: renderTarget.colorPixelFormat,
        into: encoder
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: PendingMetalFrame / renderFrame / setVirtualControlsOverlayEnabled / drawPendingFrame
// 修改后功能: 旧 MetalRenderer 不再直接持有手柄状态和 pipeline，而是在阶段 3 过渡期委托新的 VirtualControlsMetalRenderer 保持兼容路径可运行。
private struct PendingMetalFrame {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var renderFrameSnapshot: RenderFrameSnapshot?
}

private let virtualControlsMetalRenderer: VirtualControlsMetalRenderer
private var isVirtualControlsOverlayEnabled = false

func renderFrame(_ context: RuntimeFrameContext) {
    // ... 继续缓存场景数据
    if isVirtualControlsOverlayEnabled {
        virtualControlsMetalRenderer.renderFrame(context)
    } else {
        virtualControlsMetalRenderer.invalidatePendingFrame()
    }
}

func setVirtualControlsOverlayEnabled(_ isEnabled: Bool) {
    isVirtualControlsOverlayEnabled = isEnabled
    if !isEnabled {
        virtualControlsMetalRenderer.invalidatePendingFrame()
    }
}

func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    let envelope = CombinedMetalFrameEnvelope(
        frameIndex: pendingFrame.frameIndex,
        presentation: pendingFrame.presentation,
        viewportLayout: pendingFrame.viewportLayout,
        drawablePixelSize: drawablePixelSize,
        colorPixelFormat: renderTarget.colorPixelFormat
    )

    // ... 继续执行场景编码

    if isVirtualControlsOverlayEnabled {
        virtualControlsMetalRenderer.encodePendingFrame(
            matching: envelope,
            into: encoder
        )
    }
}
```

变更说明：

- 旧 `MetalRenderer` 现在仍然保留“过渡期 presenter”角色，但手柄的状态缓存和 encode 已经委托给新 `VirtualControlsMetalRenderer`。
- `PendingMetalFrame` 不再保存 `virtualControls`，说明手柄状态已经从旧组合实现内部抽离。
- `setVirtualControlsOverlayEnabled(_:)` 现在只维护过渡期开关语义，并在关闭时主动清空新手柄 renderer 的 pending 状态。
- 这样阶段 3 就能先拆出手柄 renderer，而不用立刻切平台装配。

## 4. `CombinedMetalFrameDrawer.swift` 预留 overlay renderers 组合接口

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 属性定义 / init / drawPendingFrame
// 修改前功能: 真实组合层当前只认识 SceneMetalRenderer，只能执行 scene-only pass。
private let sceneRenderer: SceneMetalRenderer

init?(
    deviceProvider: any MetalDeviceProviding,
    drawScheduler: any MetalDrawScheduling,
    sceneRenderer: SceneMetalRenderer
) { ... }

func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    let envelope = CombinedMetalFrameEnvelope(...)
    sceneRenderer.encodePendingFrame(
        matching: envelope,
        into: encoder
    )
    encoder.endEncoding()
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 属性定义 / init / drawPendingFrame
// 修改后功能: 组合层增加 overlayRenderers 扩展点，为阶段 4 把 VirtualControlsMetalRenderer 接入同一 host-owned pass 做准备。
private let sceneRenderer: SceneMetalRenderer
private let overlayRenderers: [any MetalComposableRenderer]

init?(
    deviceProvider: any MetalDeviceProviding,
    drawScheduler: any MetalDrawScheduling,
    sceneRenderer: SceneMetalRenderer,
    overlayRenderers: [any MetalComposableRenderer] = []
) {
    // ... 保持现有 MetalContext 初始化逻辑
    self.sceneRenderer = sceneRenderer
    self.overlayRenderers = overlayRenderers
}

func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    let envelope = CombinedMetalFrameEnvelope(...)
    sceneRenderer.encodePendingFrame(
        matching: envelope,
        into: encoder
    )
    for overlayRenderer in overlayRenderers {
        overlayRenderer.encodePendingFrame(
            matching: envelope,
            into: encoder
        )
    }
    encoder.endEncoding()
}
```

变更说明：

- 这一步还没有真正把 `VirtualControlsMetalRenderer` 接进平台装配，但组合层接口已经准备好了。
- 当前默认参数仍然是空数组，所以阶段 2 的 scene-only 新链路行为不变。
- 等阶段 4 切平台装配时，只需要把 `VirtualControlsMetalRenderer` 注册进来，而不需要再改组合层 API。

## 5. 本轮没有进入的内容

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: loadView()
// 说明: 本轮没有修改 iOS 的装配逻辑。
// 说明: iOS `.metal` 仍然继续走旧 MetalRenderer 兼容路径，`.uiView` 仍保持阶段 2 的 scene-only 新链路。

// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: loadView()
// 说明: 本轮没有修改 macOS 装配逻辑。
// 说明: macOS 继续只注册 SceneMetalRenderer + CombinedMetalFrameDrawer，不接入虚拟手柄 renderer。
```

说明：

- 这条记录很关键，因为它说明阶段 3 只拆“手柄 renderer 本体”，没有提前把“平台怎么切到新链路”混进来。
- 当前平台层还是阶段 2 的装配状态；真正把 `VirtualControlsMetalRenderer` 接进 `CombinedMetalFrameDrawer` 的平台注册，会留到阶段 4 统一处理。

## 结果总结

- `VirtualControlsMetalRenderer` 已正式落地，手柄 Metal 路径已经成为独立 renderer。
- `VirtualControlsMetalPipeline` 已收敛为纯 encode helper，不再持有装配期开关。
- 旧 `MetalRenderer` 已改成过渡期委托新手柄 renderer 的兼容路径。
- `CombinedMetalFrameDrawer` 已具备组合 overlay renderers 的接口，但当前平台装配还没有接进去。

## 验证结果

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮手柄 renderer 拆分、旧 presenter 兼容改造和组合层接口扩展是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 验证阶段 3 改动后，iOS 工程在旧 `.metal` 兼容路径和现有 `.uiView` 路径下仍可通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 验证阶段 3 改动后，macOS 的 scene-only 方案三链路仍可通过编译。
# 结果: 命令 exit code 0（构建通过）
```
