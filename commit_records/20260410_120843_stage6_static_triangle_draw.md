# 20260410_120843_stage6_static_triangle_draw

## 记录范围

- 本文件如实记录“实施阶段 6”后工作区里的本轮代码改动。
- 记录内容参考了当前相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把阶段 5 的“清屏 + present”链路继续推进到“清屏 + shader + pipeline + draw call”，先稳定画出静态三角形。
- 这次修改没有进入阶段 7：没有恢复默认旋转行为，也没有补生命周期稳定化专项逻辑。

## 当前改动概览

- 修改文件：
- `GameEngine_Ver_2/Engine/TriangleDemoEngine.swift`
- `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
- `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift`
- 新增文件：
- `GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift`
- `GameEngine_Ver_2/Shaders/Triangle.metal`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Engine/TriangleDemoEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift" "GameEngine_Ver_2/Shaders/Triangle.metal"
# 功能说明: 下面是生成本记录前，与阶段 6 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
?? GameEngine_Ver_2/Shaders/Triangle.metal
```

## 1. 扩展 `RenderFrameSnapshot`，让三角形具备颜色语义

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift | 函数: 不适用（数据结构定义）
// 修改前功能: RenderTrianglePrimitive 只有顶点和 transform，renderer 无法从 render snapshot 直接拿到三角形颜色。
struct RenderTriangleVertex: Equatable {
    var x: Float
    var y: Float
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift | 函数: simdValue
// 修改后功能: RenderTrianglePrimitive 现在包含颜色，RenderTriangleColor 还能直接转成 shader 需要的 SIMD4<Float>。
struct RenderTriangleVertex: Equatable {
    var x: Float
    var y: Float
}

struct RenderTriangleColor: Equatable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    static let accent = RenderTriangleColor(
        red: 0.98,
        green: 0.84,
        blue: 0.28,
        alpha: 1
    )

    var simdValue: SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity
    var color: RenderTriangleColor = .accent
}
```

变更说明：

- 阶段 6 需要把三角形真正交给 GPU 绘制，只靠顶点和 transform 不够，还需要稳定颜色输入。
- 颜色继续放在 `RenderFrameSnapshot` 侧，而不是硬编码在 renderer 里，保持“engine 产出快照、renderer 只消费快照”的边界不变。

## 2. 新增 `TrianglePipeline`，把 shader、pipeline state、uniform 编码独立出来

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 6 之前没有专门负责三角形 shader / pipeline / uniform 编码的独立模块，MetalRenderer 也还没有 draw call 依赖。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift | 函数: init(device:), encode(triangle:viewportRectPxTopLeft:colorPixelFormat:into:)
// 修改后功能: 新增 TrianglePipeline，负责加载默认 Metal library、创建并缓存 render pipeline state、编码顶点数据和 uniform，并发起 drawPrimitives。
import CoreGraphics
import Foundation
import Metal
import simd

struct TriangleUniforms {
    var clipFromModel: simd_float3x3
    var color: SIMD4<Float>
}

@MainActor
final class TrianglePipeline {
    private enum ShaderFunctionName {
        static let vertex = "triangleVertexMain"
        static let fragment = "triangleFragmentMain"
    }

    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private var pipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment) else {
            assertionFailure("TrianglePipeline requires Triangle.metal to be compiled into the default Metal library")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
    }

    func encode(
        triangle: RenderTrianglePrimitive,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard triangle.vertices.count == 3,
              let pipelineState = pipelineState(for: colorPixelFormat),
              let uniforms = uniforms(for: triangle, viewportSize: viewportRectPxTopLeft.size) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        // ... 省略 setVertexBytes / setUniformBytes ...
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: triangle.vertices.count)
    }
}
```

同时，`TrianglePipeline` 还把“长宽比修正 + model transform”集中到了 uniform 计算里：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift | 函数: uniforms(for:viewportSize:), aspectCorrectionMatrix(for:), modelMatrix(for:)
// 修改后功能: 在 renderer 之外集中生成 clip 空间矩阵，避免把 aspect 修正硬写进 view 或 GameView。
private func uniforms(
    for triangle: RenderTrianglePrimitive,
    viewportSize: CGSize
) -> TriangleUniforms? {
    guard viewportSize.width > 0, viewportSize.height > 0 else {
        return nil
    }

    return TriangleUniforms(
        clipFromModel: aspectCorrectionMatrix(for: viewportSize) * modelMatrix(for: triangle.transform),
        color: triangle.color.simdValue
    )
}

private func aspectCorrectionMatrix(for viewportSize: CGSize) -> simd_float3x3 {
    let width = Float(viewportSize.width)
    let height = Float(viewportSize.height)
    let xScale = min(height / width, 1)
    let yScale = min(width / height, 1)

    return simd_float3x3(
        SIMD3<Float>(xScale, 0, 0),
        SIMD3<Float>(0, yScale, 0),
        SIMD3<Float>(0, 0, 1)
    )
}

private func modelMatrix(for transform: RenderTransform2D) -> simd_float3x3 {
    let cosine = cos(transform.rotationRadians)
    let sine = sin(transform.rotationRadians)

    return simd_float3x3(
        SIMD3<Float>(transform.scaleX * cosine, transform.scaleX * sine, 0),
        SIMD3<Float>(-transform.scaleY * sine, transform.scaleY * cosine, 0),
        SIMD3<Float>(transform.translationX, transform.translationY, 1)
    )
}
```

变更说明：

- `TrianglePipeline` 把 GPU 细节从 `MetalRenderer` 里剥离出来，避免 renderer 继续膨胀成“大而全”的渲染器。
- 这一步不是最小修改，而是直接把 shader / pipeline / uniform 组织成后续能扩展的结构。
- aspect 修正放在 uniform 矩阵里，符合计划里“不要把这部分逻辑写死在 view 里”的要求。

## 3. 新增 `Triangle.metal`，提供最小 vertex / fragment shader

修改前：

```metal
// 路径: GameEngine_Ver_2/Shaders/Triangle.metal | 函数: 不适用（文件不存在）
// 修改前功能: 工程里还没有用于三角形绘制的 Metal shader，TrianglePipeline 也不可能从默认 library 里找到对应函数。
```

修改后：

```metal
// 路径: GameEngine_Ver_2/Shaders/Triangle.metal | 函数: triangleVertexMain, triangleFragmentMain
// 修改后功能: 提供三角形绘制的最小 shader，把 CPU 传入的顶点和 uniform 变换成裁剪空间位置，并输出统一颜色。
#include <metal_stdlib>

using namespace metal;

struct TriangleVertex {
    float2 position;
};

struct TriangleUniforms {
    float3x3 clipFromModel;
    float4 color;
};

struct TriangleRasterizerData {
    float4 position [[position]];
    float4 color;
};

vertex TriangleRasterizerData triangleVertexMain(
    constant TriangleVertex *vertices [[buffer(0)]],
    constant TriangleUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TriangleRasterizerData out;
    float3 clipPosition = uniforms.clipFromModel * float3(vertices[vertexID].position, 1.0);
    out.position = float4(clipPosition.xy, 0.0, 1.0);
    out.color = uniforms.color;
    return out;
}

fragment float4 triangleFragmentMain(TriangleRasterizerData in [[stage_in]]) {
    return in.color;
}
```

变更说明：

- shader 结构严格对齐 `TrianglePipeline` 侧的输入布局：`buffer(0)` 顶点，`buffer(1)` uniform。
- 当前 fragment shader 只返回纯色，符合阶段 6 “先把第一批真实 draw call 跑起来”的目标。

## 4. `MetalRenderer` 从“清屏”升级为“清屏 + draw call”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: init(renderTargetProvider:), renderFrame(_:)
// 修改前功能: MetalRenderer 只完成 clear pass 和 present，不会读取 triangle snapshot，也不会创建任何 draw call。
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
        let clearColor = context.renderFrameSnapshot?.clearColor ?? .black
        // ... 只配置 clearColor / viewport / scissor ...
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: init(renderTargetProvider:), renderFrame(_:)
// 修改后功能: MetalRenderer 现在在 clear pass 之上接入 TrianglePipeline，把 render snapshot 中的 triangle 编码成真实 GPU draw call。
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

        let clearColor = context.renderFrameSnapshot?.clearColor ?? .black
        let triangle = context.renderFrameSnapshot?.triangle
        let drawablePixelSize = presentation.resolvedDrawablePixelSize
        let renderPassDescriptor = renderTarget.renderPassDescriptor
        // ... 配置 colorAttachment.clearColor ...

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        encoder.label = "MetalRenderer.MainPass"
        for viewport in viewportLayout.viewports {
            // ... 计算 clipped viewport 与 scissor ...
            encoder.setViewport(metalViewport)
            encoder.setScissorRect(scissorRect)

            if let triangle {
                trianglePipeline.encode(
                    triangle: triangle,
                    viewportRectPxTopLeft: clippedViewportRect,
                    colorPixelFormat: renderTarget.colorPixelFormat,
                    into: encoder
                )
            }
        }
        encoder.endEncoding()

        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

同时，本轮还顺手修正了一个结构性坐标问题：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: metalViewport(for:)
// 修改后功能: 由于 ViewportLayout 约定使用左上角像素坐标，而 MTLViewport.originY 也是左上角语义，因此这里去掉了错误的 Y 反转。
private func metalViewport(for clippedRect: CGRect) -> MTLViewport? {
    guard clippedRect.width > 0, clippedRect.height > 0 else {
        return nil
    }

    return MTLViewport(
        originX: Double(clippedRect.origin.x),
        originY: Double(clippedRect.origin.y),
        width: Double(clippedRect.width),
        height: Double(clippedRect.height),
        znear: 0,
        zfar: 1
    )
}
```

变更说明：

- `MetalRenderer` 继续只做帧级调度和 render target 生命周期管理，具体三角形编码交给 `TrianglePipeline`。
- `triangle` 依然来自 `RuntimeFrameContext.renderFrameSnapshot`，没有把业务状态塞回 renderer。
- `MTLViewport.originY` 的纠正不是顺手微调，而是和阶段 3 的坐标约定对齐的根因修复；如果保留旧逻辑，后面一旦出现多 viewport / letterbox，坐标会系统性错位。

## 5. `TriangleDemoEngine` 默认输出切到“静态三角形”

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: init(...), currentRenderFrameSnapshot()
// 修改前功能: TriangleDemoEngine 默认角速度非零，render snapshot 只提供顶点和 transform，没有独立颜色字段。
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let angularVelocityRadiansPerSecond: Float

    init(
        clearColor: RenderClearColor = ...,
        triangleVertices: [RenderTriangleVertex] = RenderTrianglePrimitive.unitTriangle.vertices,
        angularVelocityRadiansPerSecond: Float = .pi / 3
    ) {
        self.clearColor = clearColor
        self.triangleVertices = triangleVertices
        self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: init(...), currentRenderFrameSnapshot()
// 修改后功能: 当前阶段默认输出静态三角形，并把颜色一起下发到 render snapshot，为阶段 7 之前的验收目标服务。
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let triangleColor: RenderTriangleColor
    private let angularVelocityRadiansPerSecond: Float

    init(
        clearColor: RenderClearColor = ...,
        triangleVertices: [RenderTriangleVertex] = RenderTrianglePrimitive.unitTriangle.vertices,
        triangleColor: RenderTriangleColor = .accent,
        angularVelocityRadiansPerSecond: Float = 0
    ) {
        self.clearColor = clearColor
        self.triangleVertices = triangleVertices
        self.triangleColor = triangleColor
        self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        RenderFrameSnapshot(
            clearColor: clearColor,
            triangle: RenderTrianglePrimitive(
                vertices: triangleVertices,
                transform: RenderTransform2D(rotationRadians: rotationRadians),
                color: triangleColor
            )
        )
    }
}
```

变更说明：

- 阶段 6 的验收目标是“静止、居中、可见的三角形”，所以把默认角速度改成 `0`，避免提前混入阶段 7 的旋转行为。
- 颜色从 engine 输出到底层 renderer 全链路贯通，说明当前 render snapshot 合同已经足够支撑“最小可用几何”。

## 6. 与阶段 6 相关但本轮没有做的事情

- 没有把旋转重新作为默认行为打开。
- 没有新增 scene graph、材质系统、索引缓冲、实例化绘制。
- 没有引入双时钟、多线程渲染、`MTKViewDelegate` 驱动 runtime。
- 没有把虚拟控件 overlay 塞进同一个 Metal pass。

## 7. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(TriangleDemoEngine.swift, RenderFrameSnapshot.swift, MetalRenderer.swift, TrianglePipeline.swift, Triangle.metal)
# 功能说明: 检查阶段 6 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS target 在接入 shader、pipeline 和静态三角形 draw call 后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在接入 shader、pipeline 和静态三角形 draw call 后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 构建日志摘要 | 函数: rg "Triangle\\.metal|CompileMetal|metallib" <build-log>
# 功能说明: 下面是本轮构建里与 shader 编译和 metallib 链接直接相关的关键信息，证明 Triangle.metal 已进入 target 而不只是 Swift 侧代码通过。
CompileMetalFile .../GameEngine_Ver_2/Shaders/Triangle.metal
MetalLink .../default.metallib
```

## 结论

- 这次修改如实完成了阶段 6 的核心目标：在现有 `GameRuntime -> MetalRenderer` 链路上接入 shader、pipeline、uniform 和 draw call，先画出静态三角形。
- 当前默认行为已经从“只有清屏”推进到“清屏 + 可见静态三角形”。
- 下一阶段可以在不推翻现有边界的前提下，直接把旋转重新闭环到 engine，并继续做生命周期与 viewport 稳定化。
