# 20260420_190018_stage3_steering_indicator_metal_renderer_pipeline_and_shader

## 记录范围

- 本文件如实记录 `@.cursor/plans/方向弧hud计划_672eb3b6.plan.md` 的“阶段 3：新增独立 Metal renderer / pipeline / shader”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_190018` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、当前 `git diff` 行为、当前源码、`ReadLints` 与 `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个新文件：
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift`
  - `GameEngine_Ver_2/Shaders/SteeringIndicator.metal`
- 本轮**没有**进入 `iOSViewController` overlay 装配阶段，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段3记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动全部是阶段3新增的 3 个未跟踪文件。
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
?? GameEngine_Ver_2/Shaders/SteeringIndicator.metal
```

```bash
# 文件路径: 本轮阶段3相关路径的 git diff 行为
# 函数/命令: git diff -- "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift" "GameEngine_Ver_2/Shaders/SteeringIndicator.metal"
# 功能说明: 当前没有 tracked diff 输出，因为这 3 个文件全部是新建未跟踪文件；因此本记录需要结合 git status 与当前文件内容来如实说明新增代码。
# 无输出（3 个文件均为新建未跟踪文件）
```

从当前 changes 看，这一轮不是把方向弧接进 iOS 组装层，也不是调整布局 resolver，而是先把“**独立 steering indicator 的 Metal 侧渲染链**”补齐成 compile-ready 状态：

- 独立 `MetalComposableRenderer`
- 独立 `MetalPipeline`
- 独立 `.metal` shader 入口

也就是说，这次修改解决的是：

- 谁负责从 `RenderFrameSnapshot.steeringIndicator` 读取 pending frame
- 谁负责把阶段2解析出来的布局几何编码到 Metal pass
- 弧带和红色小三角在 GPU 端分别用什么着色入口绘制

## 1. `SteeringIndicatorMetalRenderer.swift`：新增独立 overlay renderer

在修改前，并没有 steering indicator 对应的独立 Metal renderer：

- `RaceHUDMetalRenderer` 只处理 `raceHUD`
- 方向弧的 snapshot 虽然在阶段1已经进入 `RenderFrameSnapshot`
- 但 runtime 还没有任何 renderer 会去消费它

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: 新文件（阶段3前不存在）
// 修改前功能: 无此文件，steering indicator 还没有独立的 MetalComposableRenderer 负责缓存并编码 pending frame。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: renderFrame(_:) / encodePendingFrame(matching:into:)
// 修改后功能: 新增独立 steering overlay renderer，按 frameIndex 缓存 steeringIndicator snapshot，并在 combined drawer 的主 pass 里把编码委托给 pipeline。
@MainActor
final class SteeringIndicatorMetalRenderer: MetalComposableRenderer {
    private struct PendingSteeringIndicatorMetalFrame {
        var frameIndex: UInt64
        var indicator: RenderSteeringIndicatorSnapshot
    }

    private let steeringIndicatorMetalPipeline: SteeringIndicatorMetalPipeline
    private var pendingFrame: PendingSteeringIndicatorMetalFrame?

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let indicator = context.renderFrameSnapshot?.steeringIndicator else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingSteeringIndicatorMetalFrame(
            frameIndex: context.frameIndex,
            indicator: indicator
        )
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex else {
            return
        }

        steeringIndicatorMetalPipeline.encode(
            indicator: pendingFrame.indicator,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

这里真正冻结下来的边界是：

1. **renderer 只认 snapshot，不回读 world**
   - 数据来源固定为 `context.renderFrameSnapshot?.steeringIndicator`
   - 它不直接碰 `RaceWorld`、输入层或布局层

2. **pending frame 语义和现有 HUD 链一致**
   - 先在 `renderFrame(_:)` 缓存
   - 再在 `encodePendingFrame(...)` 按 `frameIndex` 对齐后编码

3. **布局 / GPU 编码继续下沉给 pipeline**
   - renderer 本身只做快照缓存和 envelope 对接
   - 不在这一层混入具体绘制数学

所以，这一文件的作用不是开始画图，而是把 steering indicator 接进现有 `MetalComposableRenderer` 体系。

## 2. `SteeringIndicatorMetalPipeline.swift`：新增独立编码管线

在修改前，没有 steering indicator 专用的 pipeline：

- 现有 `RaceHUDMetalPipeline` 只会处理 lap/time/restart HUD
- 阶段2已经能算出 `SteeringIndicatorResolvedLayout`
- 但还没有任何地方把这些几何结果转成 Metal vertex/uniform/pipeline state

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: 新文件（阶段3前不存在）
// 修改前功能: 无此文件，方向弧 HUD 还没有独立的 Metal 编码管线去消费阶段2解析出的布局结果。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: encode(...) / encodeArc(...) / encodeTriangle(...) / arcUniforms(...) / triangleVertices(...)
// 修改后功能: 新增 steering indicator 专用 Metal pipeline，消费阶段2布局解析结果并分别编码半透明弧带和红色小三角。
@MainActor
final class SteeringIndicatorMetalPipeline {
    private enum ShaderFunctionName {
        static let arcVertex = "steeringIndicatorArcVertexMain"
        static let arcFragment = "steeringIndicatorArcFragmentMain"
        static let triangleVertex = "steeringIndicatorTriangleVertexMain"
        static let triangleFragment = "steeringIndicatorTriangleFragmentMain"
    }

    func encode(
        indicator: RenderSteeringIndicatorSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let layout = SteeringIndicatorLayoutResolver.resolve(
            indicator: indicator,
            presentation: presentation,
            viewportLayout: viewportLayout
        ),
        let viewport = fullSurfaceViewport(from: presentation),
        let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        encoder.setDepthStencilState(overlayDepthStencilState)

        encodeArc(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeTriangle(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

这一层实际做了四件关键事：

1. **消费阶段2的 CPU 布局结果**
   - `SteeringIndicatorLayoutResolver.resolve(...)`
   - 说明阶段2和阶段3已经正式串起来了

2. **统一 overlay 深度和混合策略**
   - `depthCompareFunction = .always`
   - `isDepthWriteEnabled = false`
   - alpha blending 开启

3. **弧带与三角形分管线编码**
   - 弧带走 quad + uniform 的解析式编码
   - 三角形走 CPU 顶点 + 简单 fragment 填色

4. **继续沿用全屏 viewport/scissor + 逻辑坐标转 clip**
   - 不额外引入第二套局部坐标系
   - 这和现有 `RaceHUDMetalPipeline` 的主策略一致

在更细的实现上，`arcUniforms(...)` 与 `triangleVertices(...)` 分别把阶段2的布局转成 GPU 侧真正需要的数据：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: arcUniforms(...) / triangleVertices(...)
// 修改后功能: 把 CPU 侧的弧心、半径、厚度、角度和游标位置翻译成 arc uniform 与红色小三角顶点。
private func arcUniforms(
    for layout: SteeringIndicatorResolvedLayout,
    presentation: PresentationState
) -> SteeringIndicatorArcUniforms? {
    let outerRadius = layout.arcRadius + (layout.arcThickness * 0.5) + 2
    // ... clipPoint / clipHalfSize 计算 ...
    return SteeringIndicatorArcUniforms(
        centerClip: centerClip,
        halfSizeClip: halfSizeClip,
        halfSizePoints: SIMD2(Float(outerRadius), Float(outerRadius)),
        fillColor: rgba(0.95, 0.97, 1.0, 0.26),
        radiusPoints: Float(layout.arcRadius),
        bandHalfThicknessPoints: Float(layout.arcThickness * 0.5),
        startAngleRadians: Float(layout.arcStartAngleRadians),
        endAngleRadians: Float(layout.arcEndAngleRadians)
    )
}

private func triangleVertices(
    for layout: SteeringIndicatorResolvedLayout,
    presentation: PresentationState
) -> [SteeringIndicatorTriangleVertex]? {
    let directionToCenter = CGVector(
        dx: layout.arcCenter.x - layout.indicatorCenter.x,
        dy: layout.arcCenter.y - layout.indicatorCenter.y
    )
    // ... 归一化方向、法线和 tip/base 顶点计算 ...
    return [
        SteeringIndicatorTriangleVertex(positionClip: tipClip),
        SteeringIndicatorTriangleVertex(positionClip: baseLeftClip),
        SteeringIndicatorTriangleVertex(positionClip: baseRightClip)
    ]
}
```

所以，这个 pipeline 并不是简单照抄 `RaceHUDMetalPipeline`，而是把“弧带走解析 shader，小三角走显式顶点”的职责拆开了。

## 3. `SteeringIndicator.metal`：新增弧带与三角形 shader 入口

在修改前，并没有 steering indicator 对应的 `.metal` 文件：

- `RaceHUD.metal` 里只有圆角矩形和 glyph 的入口
- 不存在针对 ring-segment arc 或 steering triangle 的 shader entry points

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/SteeringIndicator.metal
// 函数/作用域: 新文件（阶段3前不存在）
// 修改前功能: 无此文件，方向弧 HUD 没有自己的 Metal shader 入口。
// 无此文件。
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/SteeringIndicator.metal
// 函数/作用域: steeringIndicatorArcVertexMain / steeringIndicatorArcFragmentMain / steeringIndicatorTriangleVertexMain / steeringIndicatorTriangleFragmentMain
// 修改后功能: 新增 steering indicator 专用 shader 入口，分别负责解析式弧带与显式三角形的 GPU 绘制。
vertex SteeringIndicatorRasterizerData steeringIndicatorArcVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant SteeringIndicatorArcUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    SteeringIndicatorRasterizerData out;
    float2 localPosition = localPositions[vertexID];
    out.position = float4(
        uniforms.centerClip + localPosition * uniforms.halfSizeClip,
        0.0,
        1.0
    );
    out.localPosition = localPosition * uniforms.halfSizePoints;
    return out;
}

fragment float4 steeringIndicatorArcFragmentMain(
    SteeringIndicatorRasterizerData in [[stage_in]],
    constant SteeringIndicatorArcUniforms& uniforms [[buffer(0)]]
) {
    float radius = length(in.localPosition);
    float bandDistance = abs(radius - uniforms.radiusPoints) - uniforms.bandHalfThicknessPoints;
    float angle = atan2(in.localPosition.y, in.localPosition.x);
    // ... 角度包裹与弧段裁剪 ...
    float distanceToEdge = max(bandDistance, angularDistance);
    float coverage = 1.0 - smoothstep(-edge, edge, distanceToEdge);
    if (coverage <= 0.0) {
        discard_fragment();
    }
    float4 color = uniforms.fillColor;
    color.a *= coverage;
    return color;
}

vertex float4 steeringIndicatorTriangleVertexMain(
    constant SteeringIndicatorTriangleVertex *vertices [[buffer(0)]],
    uint vertexID [[vertex_id]]
) {
    return float4(vertices[vertexID].positionClip, 0.0, 1.0);
}

fragment float4 steeringIndicatorTriangleFragmentMain(
    constant SteeringIndicatorTriangleColor& color [[buffer(0)]]
) {
    return color.fillColor;
}
```

这一文件里真正重要的是：

1. **弧带不是手工切三角形网格，而是解析式 ring segment**
   - 先算半径距离
   - 再算角度是否落在弧段内
   - 用 `smoothstep` 做抗锯齿边缘

2. **小三角没有走复杂 SDF**
   - 直接吃 CPU 算好的 3 个 clip 顶点
   - 这让游标朝向控制保持简单直接

所以，阶段3在 shader 层选的是“弧带解析式 + 游标显式顶点”的混合策略，而不是纯 CPU 网格或纯 SDF 全包。

## 4. 阶段3明确没有做的事

这次修改**没有**进入下面这些层：

- `iOSViewController` 的 `steeringIndicatorMetalRenderer` lazy 属性
- `combinedMetalOverlayRenderers` 的顺序接入
- `runtime.addFrameRenderer(...)` 的装配变更
- 运行时画面里的实际可见集成验证

也就是说，本阶段只把 steering indicator 的 Metal 侧渲染链补成 compile-ready 状态，严格停在计划里的阶段3边界，没有提前进入阶段4的 iOS 组装。

## 5. 验证结果

### 5.1 静态检查

```bash
# 文件路径: 阶段3相关文件的静态检查摘要
# 函数/命令: ReadLints
# 功能说明: 检查本轮新增的 renderer、pipeline 与 shader 文件是否引入新的 lints。
ReadLints(
  GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift,
  GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift,
  GameEngine_Ver_2/Shaders/SteeringIndicator.metal
)
=> No linter errors found.
```

### 5.2 编译回归

```bash
# 文件路径: 阶段3的构建验证摘要
# 函数/命令: xcodebuild
# 功能说明: 验证 steering indicator 的独立 renderer / pipeline / shader 接入后，macOS / iOS Debug 目标仍可编译通过。
xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮构建日志里仍能看到一些已有 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在本轮修改前已经存在，不是这次阶段3新增 renderer / pipeline / shader 引入的问题。

## 6. 结论

这次阶段3的实质不是“方向弧已经出现在画面里”，而是把它出现在画面里之前所需的独立 Metal 渲染链先补齐：

- **已完成**
  - 新增 `SteeringIndicatorMetalRenderer`
  - 新增 `SteeringIndicatorMetalPipeline`
  - 新增 `SteeringIndicator.metal`
  - 把阶段2的布局解析结果正式接入 Metal 编码链
  - 为弧带配置了解析式 fragment 绘制
  - 为红色小三角配置了显式顶点 + fragment 填色路径
  - 完成 lints、macOS build、iOS build 回归

- **本轮没有做**
  - 没有改 `iOSViewController`
  - 没有把 renderer 加入 `combinedMetalOverlayRenderers`
  - 没有修改 overlay 顺序
  - 没有做画面可见性的最终集成
  - 没有提交代码

到生成本记录前，工作区里与本轮阶段3直接相关的 changes 全部是 `3` 个新建未跟踪文件；生成本记录后，本文件会作为新的 `commit_records` 条目额外出现。

## 7. 生成记录后的工作区状态

```bash
# 文件路径: 生成本记录文件后的工作区状态
# 函数/命令: git status --short
# 功能说明: 如实保留新增本记录后，工作区出现的额外未跟踪 markdown 条目。
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
?? GameEngine_Ver_2/Shaders/SteeringIndicator.metal
?? commit_records/20260420_190018_stage3_steering_indicator_metal_renderer_pipeline_and_shader.md
```
