# 20260410_230845_stage3_metal_virtual_controls_rendering

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal手柄方案二_5468e288.plan.md` 的“阶段 3：实现 Metal 虚拟手柄绘制本体”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段完成了 `Metal` 虚拟手柄的真实编码逻辑与 `VirtualControls.metal` shader；仍未进入阶段 4 的 `.metal` / `.uiView` 枚举接线，因此当前 Metal 手柄实现已落地，但默认仍未切成可见后端。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift" "GameEngine_Ver_2/Shaders/VirtualControls.metal"
# 功能说明: 下面是生成本记录前，与阶段 3 直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
?? GameEngine_Ver_2/Shaders/VirtualControls.metal
```

## 1. `MetalRenderer.swift` 改为显式装配真实的 `VirtualControlsMetalPipeline`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: init?(deviceProvider:drawScheduler:)
// 功能说明: 阶段 2 时这里只要求一个无参的占位 pipeline；还没有把真实 shader 依赖纳入初始化成功条件。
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

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: init?(deviceProvider:drawScheduler:)
// 功能说明: 阶段 3 将真实的 Metal 手柄 pipeline 接入初始化链，要求默认库中存在 VirtualControls.metal 对应的 shader 入口。
init?(
    deviceProvider: any MetalDeviceProviding,
    drawScheduler: any MetalDrawScheduling
) {
    guard let metalContext = MetalContext(device: deviceProvider.metalDevice),
          let trianglePipeline = TrianglePipeline(device: metalContext.device),
          let virtualControlsMetalPipeline = VirtualControlsMetalPipeline(device: metalContext.device) else {
        return nil
    }

    self.drawScheduler = drawScheduler
    self.metalContext = metalContext
    self.trianglePipeline = trianglePipeline
    self.virtualControlsMetalPipeline = virtualControlsMetalPipeline
}
```

变更说明：

- 这里不再接受一个“空对象式”的无参 pipeline，而是明确要求 `VirtualControlsMetalPipeline(device:)` 成功创建。
- 这意味着 `VirtualControls.metal` 已经成为默认 Metal library 的一部分，否则初始化会失败。

## 2. `MetalRenderer.swift` 保留单一 onscreen presenter，并把注释语义更新到阶段 3

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 阶段 2 的注释强调这里只是把 virtualControls 状态线程进缓存链路，为后续真实 overlay 绘制预留入口。
// Stage 2 threads virtual-controls state into the Metal frame cache so
// Stage 3 can append the real overlay draw after scene encoding.
virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: pendingFrame.presentation,
    colorPixelFormat: renderTarget.colorPixelFormat,
    into: encoder
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 阶段 3 已经变成真实的 overlay 编码调用，但仍明确保持“同一个 host-owned pass、同一个 present 所有者”的架构边界。
// The Metal overlay draw stays in the same host-owned pass so stage 4
// can switch backends without introducing a second onscreen presenter.
virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: pendingFrame.presentation,
    colorPixelFormat: renderTarget.colorPixelFormat,
    into: encoder
)
```

变更说明：

- 这一步没有引入第二个会 `present` 的 Metal renderer。
- 真实的 Metal 手柄绘制仍然发生在 `MetalRenderer.drawPendingFrame(to:)` 持有的那一次 host-owned render pass 里。

## 3. `VirtualControlsMetalPipeline.swift` 从 no-op 升级为真实的 Metal 手柄编码器

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: encode(virtualControls:presentation:colorPixelFormat:into:)
// 功能说明: 阶段 2 只有接口骨架，当前函数是 no-op，不产生任何绘制。
import Metal

@MainActor
final class VirtualControlsMetalPipeline {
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

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: init?(device:) / encode(virtualControls:presentation:colorPixelFormat:into:)
// 功能说明: 阶段 3 将该类型升级为真实的 Metal overlay 编码器，负责圆形控件、程序化字形、blend state 与屏幕空间坐标换算。
import CoreGraphics
import Metal
import simd

@MainActor
final class VirtualControlsMetalPipeline {
    private enum ShaderFunctionName {
        static let circleVertex = "virtualControlsCircleVertexMain"
        static let circleFragment = "virtualControlsCircleFragmentMain"
        static let glyphVertex = "virtualControlsGlyphVertexMain"
        static let glyphFragment = "virtualControlsGlyphFragmentMain"
    }

    private let device: MTLDevice
    private let circleVertexFunction: MTLFunction
    private let circleFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var isEnabled = false

    init?(device: MTLDevice) {
        // ... 从默认库加载 VirtualControls.metal 里的 circle / glyph shader ...
    }

    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard isEnabled,
              virtualControls.isEnabled,
              let layout = virtualControls.layout,
              let viewport = fullSurfaceViewport(from: presentation),
              let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        // 先画摇杆底座，再画摇杆 knob，再画按钮圆形和 A/B glyph。
        // ... encodeCircle(...)
        // ... encodeGlyph(...)
    }
}
```

变更说明：

- 这个文件从“空调用形状”升级成了真正的绘制实现。
- 当前 pipeline 内部已经包含：
  - 圆形 uniform / glyph uniform
  - circle pipeline state 与 glyph pipeline state
  - alpha blending 配置
  - 逻辑坐标到 clip 空间的换算
  - 摇杆底座、摇杆 knob、按钮圆形的颜色与按压态
  - `A/B` 的程序化 glyph 绘制

## 4. Metal 手柄的圆形控件通过 circle pass 绘制，并显式打开 alpha blending

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: 不适用（阶段 2 没有 circle pass）
// 功能说明: 修改前不存在圆形控件的 pipeline state、uniform 和 encodeCircle(...) 逻辑。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: encodeCircle(...) / circlePipelineState(for:) / configureAlphaBlending(for:)
// 功能说明: 圆形控件统一走 circle pass，并通过 alpha blending 保持半透明底座、描边和按压态颜色。
private func encodeCircle(
    primitive: VirtualControlCirclePrimitive,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let pipelineState = circlePipelineState(for: colorPixelFormat),
          let uniforms = circleUniforms(for: primitive, presentation: presentation) else {
        return
    }

    encoder.setRenderPipelineState(pipelineState)
    // ... 绑定 quad 顶点和 circle uniforms ...
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
}

private func configureAlphaBlending(for attachment: MTLRenderPipelineColorAttachmentDescriptor?) {
    guard let attachment else {
        return
    }

    attachment.isBlendingEnabled = true
    attachment.rgbBlendOperation = .add
    attachment.alphaBlendOperation = .add
    attachment.sourceRGBBlendFactor = .sourceAlpha
    attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
    attachment.sourceAlphaBlendFactor = .sourceAlpha
    attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
}
```

变更说明：

- 这部分对应计划中的“摇杆底座、摇杆 knob、按钮圆形及按压态”。
- 颜色值与 `UIView` 版保持同一风格，Metal 版只是把绘制后端改成 GPU。

## 5. `A/B` 标签采用程序化 glyph，而不是新建字体/纹理资产链路

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: 不适用（阶段 2 没有 glyph pass）
// 功能说明: 修改前不存在字形 pipeline、glyph uniform 和 A/B 程序化字形逻辑。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: encodeGlyph(...) / glyphUniforms(...) / glyphKind(for:)
// 功能说明: A/B 标签现在通过程序化 glyph pass 绘制，不引入字体资源或纹理 atlas。
private enum GlyphKind: UInt32 {
    case a = 0
    case b = 1
}

private func encodeGlyph(
    kind: GlyphKind,
    center: CGPoint,
    size: CGFloat,
    color: SIMD4<Float>,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let pipelineState = glyphPipelineState(for: colorPixelFormat),
          let uniforms = glyphUniforms(
              kind: kind,
              center: center,
              size: size,
              color: color,
              presentation: presentation
          ) else {
        return
    }

    encoder.setRenderPipelineState(pipelineState)
    // ... 绑定 quad 顶点和 glyph uniforms ...
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
}
```

变更说明：

- 这一步严格遵守了计划里“`A/B` 标签不引入新的字体/纹理资源系统”的约束。
- 字形只依赖 `GlyphKind`、屏幕空间大小和颜色，由 fragment 中的程序化距离场完成绘制。

## 6. 新增 `VirtualControls.metal`，落地圆形 SDF 与程序化字形 shader

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/VirtualControls.metal
// 函数名: 不适用（新文件）
// 功能说明: 修改前文件不存在；Metal 虚拟手柄还没有自己的 shader 文件。
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/VirtualControls.metal
// 函数名: virtualControlsCircleVertexMain / virtualControlsCircleFragmentMain / virtualControlsGlyphVertexMain / virtualControlsGlyphFragmentMain
// 功能说明: 新增 Metal shader 文件，分别负责圆形控件的 SDF 绘制与 A/B 程序化字形绘制。
#include <metal_stdlib>

using namespace metal;

vertex VirtualControlsRasterizerData virtualControlsCircleVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant VirtualControlsCircleUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    // ... 将局部 quad 顶点扩展到对应圆形的 clip 空间 ...
}

fragment float4 virtualControlsCircleFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsCircleUniforms& uniforms [[buffer(0)]]
) {
    // ... 通过 localPosition 长度计算 coverage，并在 fill/stroke 间混合 ...
}

fragment float4 virtualControlsGlyphFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsGlyphUniforms& uniforms [[buffer(0)]]
) {
    // ... 通过线段距离场程序化生成 A/B 字形覆盖率 ...
}
```

变更说明：

- `circle` shader 负责半透明圆形、描边和边缘平滑。
- `glyph` shader 通过 `distanceToLineSegment(...)`、`glyphADistance(...)`、`glyphBDistance(...)` 等函数程序化生成字形。
- 这正是当前工程体量下最轻量的方案，不需要再引入额外资源系统。

## 7. 本阶段刻意保留“实现已就位，但默认仍未启用”的边界

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: setEnabled(_:) / encode(virtualControls:presentation:colorPixelFormat:into:)
// 功能说明: 阶段 3 已经具备真实绘制能力，但默认 `isEnabled = false`，避免在阶段 4 切换接线前与 UIView backend 重复叠画。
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
          let layout = virtualControls.layout,
          let viewport = fullSurfaceViewport(from: presentation),
          let scissorRect = fullSurfaceScissorRect(from: presentation) else {
        return
    }

    // ... 真实绘制逻辑 ...
}
```

说明：

- 这不是“没做完”，而是阶段边界控制。
- 阶段 3 负责“绘制能力存在”，阶段 4 才负责“切到哪个 backend 对用户可见”。

## 结果总结

- `VirtualControlsMetalPipeline.swift` 已经从 no-op 升级为真实的 Metal 虚拟手柄编码器。
- `VirtualControls.metal` 已新增，提供圆形控件与 `A/B` 程序化 glyph 的 shader。
- `MetalRenderer` 已经通过 `VirtualControlsMetalPipeline(device:)` 把真实 shader 依赖接入初始化链。
- 当前仍保持单一 onscreen presenter，不存在第二个 Metal renderer 抢占 `present`。
- 由于阶段 4 尚未接线，Metal 手柄当前默认仍未启用，避免与现有 `UIView` 手柄重叠显示。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 3 修改后，iOS 路径编译通过，说明新 shader、真实 pipeline 与 MetalRenderer 初始化链已经打通。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 3 修改后，macOS 路径也编译通过，说明共享 MetalRenderer 与 shader 改动没有引入平台回归。
# 结果: BUILD SUCCEEDED
```

补充验证：

- `ReadLints` 针对 `MetalRenderer.swift`、`VirtualControlsMetalPipeline.swift`、`VirtualControls.metal` 返回 `No linter errors found.`。
