# 20260410_185736_stage2_metal_virtual_controls_data_path

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal手柄方案二_5468e288.plan.md` 的“阶段 2：给 MetalRenderer 补虚拟手柄数据通路，但先不真正绘制”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成 `virtualControls` 状态进入 `MetalRenderer` 缓存链路，并预留 Metal overlay 编码调用点；没有修改 `RenderFrameSnapshot`，也没有开始真正的 GPU 绘制。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift"
# 功能说明: 下面是生成本记录前，与阶段 2 直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
```

## 1. `PendingMetalFrame` 新增 `virtualControls`，把虚拟手柄状态纳入 Metal 帧缓存

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: MetalRenderer.PendingMetalFrame
// 修改前功能: Metal 帧缓存只保存场景绘制需要的 presentation、viewportLayout 和 renderFrameSnapshot。
private struct PendingMetalFrame {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var renderFrameSnapshot: RenderFrameSnapshot?
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: MetalRenderer.PendingMetalFrame
// 修改后功能: 在不修改 RenderFrameSnapshot 的前提下，把 virtualControls 状态与场景快照一起缓存到同一帧的 Metal 提交上下文中。
private struct PendingMetalFrame {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var renderFrameSnapshot: RenderFrameSnapshot?
    var virtualControls: VirtualControlsState
}
```

变更说明：

- 这里遵守了计划的边界：没有把 `VirtualControlsState` 塞进 `RenderFrameSnapshot`。
- 改动点只在 `MetalRenderer` 内部缓存模型，说明虚拟手柄属于 runtime overlay 状态，而不是 engine scene snapshot。

## 2. `MetalRenderer` 新增 `virtualControlsMetalPipeline` 成员，固定后续 overlay backend 的使用点

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: MetalRenderer 属性区 / init?(...)
// 修改前功能: MetalRenderer 只持有 trianglePipeline，没有 Metal 虚拟手柄 backend 的实例。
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
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: MetalRenderer 属性区 / init?(...)
// 修改后功能: 先把 Metal 虚拟手柄 backend 的实例装入现有 MetalRenderer，但此阶段只建立调用链，不进行真实绘制。
private let metalContext: MetalContext
private let trianglePipeline: TrianglePipeline
private let virtualControlsMetalPipeline: VirtualControlsMetalPipeline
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
    self.virtualControlsMetalPipeline = VirtualControlsMetalPipeline()
}
```

变更说明：

- 这一步仍然没有把虚拟手柄变成第二个会 `present` 的 Metal renderer，而是继续挂在现有 `MetalRenderer` 内部。
- 这与方案二保持一致：组合发生在 `MetalRenderer` 内部，而不是 renderer 之间。

## 3. `renderFrame(_:)` 开始缓存 `context.virtualControls`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: renderFrame(_:)
// 修改前功能: 只缓存 renderFrameSnapshot，虚拟手柄状态还没有进入 Metal 路径。
pendingFrame = PendingMetalFrame(
    frameIndex: context.frameIndex,
    presentation: presentation,
    viewportLayout: viewportLayout,
    renderFrameSnapshot: context.renderFrameSnapshot
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: renderFrame(_:)
// 修改后功能: 在保持“只缓存、不取 drawable、不 present”原则不变的前提下，把 virtualControls 一并缓存进待提交帧。
pendingFrame = PendingMetalFrame(
    frameIndex: context.frameIndex,
    presentation: presentation,
    viewportLayout: viewportLayout,
    renderFrameSnapshot: context.renderFrameSnapshot,
    virtualControls: context.virtualControls ?? .disabled
)
```

变更说明：

- 这里直接消费 `RuntimeFrameContext.virtualControls`，没有改 `RuntimeFrameContext` 结构本身。
- 当当前帧没有手柄状态时，继续回落到 `.disabled`，保证缓存模型始终完整。

## 4. `drawPendingFrame(to:)` 预留 overlay pass 调用点，但当前仍是 no-op

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 修改前功能: 主 pass 只编码场景内容，完成后直接 endEncoding / present / commit。
for viewport in pendingFrame.viewportLayout.viewports {
    // ... triangle scene encoding ...
}
encoder.endEncoding()

commandBuffer.label = "MetalRenderer.CommandBuffer.\\(pendingFrame.frameIndex)"
commandBuffer.present(renderTarget.drawable)
commandBuffer.commit()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 修改后功能: 在场景编码完成后、present 前，预留虚拟手柄 overlay 的 Metal 编码调用点；此阶段调用仍为空实现。
for viewport in pendingFrame.viewportLayout.viewports {
    // ... triangle scene encoding ...
}

// Stage 2 threads virtual-controls state into the Metal frame cache so
// Stage 3 can append the real overlay draw after scene encoding.
virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: pendingFrame.presentation,
    colorPixelFormat: renderTarget.colorPixelFormat,
    into: encoder
)
encoder.endEncoding()

commandBuffer.label = "MetalRenderer.CommandBuffer.\\(pendingFrame.frameIndex)"
commandBuffer.present(renderTarget.drawable)
commandBuffer.commit()
```

变更说明：

- 这一步只是在主 pass 末尾增加了“未来的 overlay 编码入口”，没有改变单次 `present` 的所有权。
- 调用点明确位于“场景 -> 虚拟手柄 -> present”的顺序中，和计划一致。

## 5. `VirtualControlsMetalPipeline.swift` 从空占位类变成带 no-op `encode(...)` 的接口骨架

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: 不适用（类型定义）
// 修改前功能: 只有空类型占位，尚未形成可调用的 Metal overlay 接口。
@MainActor
final class VirtualControlsMetalPipeline {
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: encode(virtualControls:presentation:colorPixelFormat:into:)
// 修改后功能: 建立阶段 3 要接手的 Metal overlay 编码接口，但当前实现仍为空操作，不产生任何绘制。
import Metal

@MainActor
final class VirtualControlsMetalPipeline {
    /// Stage 2 reserves the Metal overlay call shape without drawing anything.
    /// Stage 3 will replace this no-op with the real virtual-controls encoding.
    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        _ = virtualControls
        _ = presentation
        _ = colorPixelFormat
        _ = encoder
    }
}
```

变更说明：

- 这个 `encode(...)` 的参数形状已经把阶段 3 需要的输入固定下来了：`virtualControls`、`presentation`、`colorPixelFormat`、`encoder`。
- 当前刻意保持 no-op，是为了让阶段 2 只打通通路，不提前进入真实 GPU 实现。

## 6. 本轮没有改动但被阶段 2 明确保持不变的点

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数名: RenderFrameSnapshot
// 功能说明: 本轮没有在 RenderFrameSnapshot 中加入 virtualControls。
// 功能说明: 阶段 2 选择把手柄状态保留在 RuntimeFrameContext -> PendingMetalFrame 的链路中，而不是污染 engine scene snapshot。
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
```

说明：

- 这条记录很重要，因为它对应阶段 2 计划中的硬边界：“此阶段明确不改 RenderFrameSnapshot.swift”。
- 当前的数据链路是 `RuntimeFrameContext.virtualControls -> PendingMetalFrame.virtualControls -> VirtualControlsMetalPipeline.encode(...)`。

## 结果总结

- `virtualControls` 状态现在已经跟随场景帧一起进入 `MetalRenderer` 的待提交缓存。
- `MetalRenderer` 已经具备未来追加 Metal 手柄 overlay 的调用点，但当前调用仍为 no-op。
- `VirtualControlsMetalPipeline` 已经从空类升级为带固定接口形状的骨架实现。
- 单次 onscreen 提交仍然由 `MetalRenderer.drawPendingFrame(to:)` 持有，没有引入第二个会 `present` 的 Metal renderer。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 2 修改后，iOS 路径编译通过，说明 MetalRenderer 的缓存模型与 overlay 调用点扩展未破坏 iOS 构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 2 修改后，macOS 路径也编译通过，说明共享 MetalRenderer 改动没有引入平台回归。
# 结果: BUILD SUCCEEDED
```

补充验证：

- `ReadLints` 针对 `MetalRenderer.swift` 与 `VirtualControlsMetalPipeline.swift` 返回 `No linter errors found.`。
