# 20260421_152755_stage3_driving_input_hud_unified_metal_pipeline_and_shader

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段3：迁移为统一 Metal pipeline / shader”实施后，当前工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_152755` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `3` 个源码文件：
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift`
  - `GameEngine_Ver_2/Shaders/DrivingInputHUD.metal`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段3源码修改在生成 markdown 记录前的真实工作树状态；当前是 1 个已跟踪 renderer 文件被修改，另有 2 个新的 pipeline / shader 文件处于未跟踪状态。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
?? GameEngine_Ver_2/Shaders/DrivingInputHUD.metal
```

```bash
# 文件路径: 项目根目录（阶段3源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift" "GameEngine_Ver_2/Shaders/DrivingInputHUD.metal"
# 功能说明: 统计本轮阶段3里已跟踪文件的差异规模。由于 `DrivingInputHUDMetalPipeline.swift` 与 `DrivingInputHUD.metal` 目前仍是未跟踪新文件，这个统计只覆盖了已跟踪的 renderer 改动。
 .../Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift | 8 ++++----
 1 file changed, 4 insertions(+), 4 deletions(-)
```

从当前 changes 看，这一轮的核心不是继续改布局，而是把 GPU 侧正式升级为统一 `DrivingInputHUD`：

- 新增统一的 `DrivingInputHUDMetalPipeline.swift`
- 新增统一的 `DrivingInputHUD.metal`
- 旧的 `SteeringIndicatorMetalRenderer.swift` 暂时保留原名字，但内部已经切到新 pipeline

本轮刻意不做的是：

- 不修改 `iOSViewController.swift`
- 不新建 `DrivingInputHUDMetalRenderer.swift`
- 不清理旧 `SteeringIndicatorMetalPipeline.swift` / `SteeringIndicator.metal`
- 不提前进入阶段4的 renderer 命名迁移

## 1. `DrivingInputHUDMetalPipeline.swift`：新增统一 HUD pipeline，正式把 throttle 背景扇区、前景扇区、steering 弧带和红色游标收口到同一条 GPU 链

在修改前，这个文件还不存在；GPU 侧仍然只有旧的 steering-only pipeline，油门扇形还没有自己的绘制入口。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
// 函数/作用域: 新文件（修改前不存在）
// 修改前功能: 统一 DrivingInputHUD pipeline 尚未创建；GPU 侧仍由旧的 steering-only pipeline 负责方向弧和红色三角游标，throttle 扇形没有正式的 Metal 绘制路径。
// [文件不存在]
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
// 函数/作用域: DrivingInputHUDMetalPipeline / encode(...) / encodeThrottleBackgroundSector(...) / encodeThrottleFillSector(...) / encodeSteeringArc(...) / encodeSteeringTriangle(...)
// 修改后功能: 新增统一 DrivingInputHUD pipeline，在同一条 overlay GPU 链上依次绘制 throttle 背景扇区、throttle 前景扇区、steering 弧带和红色三角游标。
@MainActor
final class DrivingInputHUDMetalPipeline {
    private enum ShaderFunctionName {
        static let sectorVertex = "drivingInputHUDSectorVertexMain"
        static let sectorFragment = "drivingInputHUDSectorFragmentMain"
        static let triangleVertex = "drivingInputHUDTriangleVertexMain"
        static let triangleFragment = "drivingInputHUDTriangleFragmentMain"
    }

    func encode(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let layout = DrivingInputHUDLayoutResolver.resolve(
            drivingInputHUD: drivingInputHUD,
            presentation: presentation,
            viewportLayout: viewportLayout
        ) else {
            return
        }

        encodeThrottleBackgroundSector(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeThrottleFillSector(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeSteeringArc(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeSteeringTriangle(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeThrottleBackgroundSector(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard layout.showsThrottleBackgroundSector,
              let uniforms = sectorUniforms(
                  center: layout.arcCenter,
                  innerRadius: layout.throttleBackgroundInnerRadius,
                  outerRadius: layout.throttleBackgroundOuterRadius,
                  startAngleRadians: layout.throttleSectorStartAngleRadians,
                  endAngleRadians: layout.throttleSectorEndAngleRadians,
                  fillColor: rgba(1.0, 0.72, 0.24, Float(Self.semantics.throttleSector.backgroundAlpha)),
                  presentation: presentation
              ) else {
            return
        }

        encodeSector(
            uniforms: uniforms,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeThrottleFillSector(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let uniforms = sectorUniforms(
            center: layout.arcCenter,
            innerRadius: layout.throttleFilledInnerRadius,
            outerRadius: layout.throttleFilledOuterRadius,
            startAngleRadians: layout.throttleSectorStartAngleRadians,
            endAngleRadians: layout.throttleSectorEndAngleRadians,
            fillColor: rgba(1.0, 0.72, 0.24, Float(Self.semantics.throttleSector.foregroundAlpha)),
            presentation: presentation
        ) else {
            return
        }

        encodeSector(
            uniforms: uniforms,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

这里真实发生的变化是：

1. 统一 HUD 的 GPU 入口已经正式存在，不再只是阶段2的几何准备。
2. throttle 背景扇区与前景扇区共享同一套 `sectorUniforms(...)` 和 `encodeSector(...)`，几何与绘制方式统一。
3. steering 弧带也被收口到同一个“环形扇区”解析式绘制模型中，后续如果继续向内扩 brake indicator，就不需要再开第三条完全独立的 GPU 方案。
4. overlay 的深度与混合语义仍然保持原先约束，没有在阶段3改变。

## 2. `DrivingInputHUD.metal`：新增统一 HUD shader，把旧 steering-only 的弧带解析式扩成可同时表示 steering 弧带和 throttle 扇区的通用扇区解析

在修改前，这个文件还不存在；Metal shader 侧只有旧 `SteeringIndicator.metal`，还不能直接表达“有内半径 + 外半径”的通用扇区。

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/DrivingInputHUD.metal
// 函数/作用域: 新文件（修改前不存在）
// 修改前功能: 统一 DrivingInputHUD shader 尚未创建；Metal library 中只有 steering-only 的 shader 函数，throttle 扇区没有独立的 GPU 解析式绘制实现。
// [文件不存在]
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/DrivingInputHUD.metal
// 函数/作用域: drivingInputHUDSectorVertexMain / drivingInputHUDSectorFragmentMain / drivingInputHUDTriangleVertexMain / drivingInputHUDTriangleFragmentMain
// 修改后功能: 新增统一扇区 + 三角游标 shader；sector fragment 通过内外半径和起止角解析任意 HUD 环形扇区，triangle shader 继续保留 steering 红色游标。
struct DrivingInputHUDSectorUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float2 padding0;
    float4 fillColor;
    float innerRadiusPoints;
    float outerRadiusPoints;
    float startAngleRadians;
    float endAngleRadians;
};

fragment float4 drivingInputHUDSectorFragmentMain(
    DrivingInputHUDRasterizerData in [[stage_in]],
    constant DrivingInputHUDSectorUniforms& uniforms [[buffer(0)]]
) {
    float radius = length(in.localPosition);
    float radialDistance = max(
        uniforms.innerRadiusPoints - radius,
        radius - uniforms.outerRadiusPoints
    );
    // CPU layout resolves steering/throttle angles in UI space (Y-down); flip Y
    // here so the analytical sector uses the same convention as the triangle cursor.
    float angle = atan2(-in.localPosition.y, in.localPosition.x);

    float angularDistance = 0.0;
    if (!angleInsideArc(angle, uniforms.startAngleRadians, uniforms.endAngleRadians)) {
        angularDistance = min(
            abs(wrappedAngleDelta(angle, uniforms.startAngleRadians)),
            abs(wrappedAngleDelta(angle, uniforms.endAngleRadians))
        ) * max(uniforms.outerRadiusPoints, 1.0);
    }

    float distanceToEdge = max(radialDistance, angularDistance);
    float edge = max(fwidth(distanceToEdge), 1e-4);
    float coverage = 1.0 - smoothstep(-edge, edge, distanceToEdge);
    if (coverage <= 0.0) {
        discard_fragment();
    }

    float4 color = uniforms.fillColor;
    color.a *= coverage;
    return color;
}

fragment float4 drivingInputHUDTriangleFragmentMain(
    constant DrivingInputHUDTriangleColor& color [[buffer(0)]]
) {
    return color.fillColor;
}
```

这一步把 GPU 的职责边界真正改掉了：

1. 旧 steering-only 的“单一弧带距离场”被升级为“通用环形扇区距离场”。
2. throttle 扇形不再需要单独写第二套几何 mesh；同一个 sector shader 就能同时覆盖背景扇区、前景扇区和 steering 弧带。
3. 红色三角游标继续保留单独的 vertex / fragment 路径，没有因为统一扇区渲染而被破坏。

## 3. `SteeringIndicatorMetalRenderer.swift`：旧 renderer 暂不改名，但内部已切到新统一 pipeline

在修改前，这个 renderer 还直接依赖旧的 `SteeringIndicatorMetalPipeline`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: 属性定义 / init?(device:) / encodePendingFrame(...)
// 修改前功能: renderer 仍直接依赖旧的 SteeringIndicatorMetalPipeline，内部编码的仍然是旧 steering-only pipeline 名称。
final class SteeringIndicatorMetalRenderer: MetalComposableRenderer {
    private let steeringIndicatorMetalPipeline: SteeringIndicatorMetalPipeline

    init?(device: MTLDevice) {
        guard let steeringIndicatorMetalPipeline = SteeringIndicatorMetalPipeline(device: device) else {
            return nil
        }

        self.steeringIndicatorMetalPipeline = steeringIndicatorMetalPipeline
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        steeringIndicatorMetalPipeline.encode(
            drivingInputHUD: pendingFrame.drivingInputHUD,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: 属性定义 / init?(device:) / encodePendingFrame(...)
// 修改后功能: renderer 仍保留旧名字以避免提前进入阶段4，但内部已经切到新的 DrivingInputHUDMetalPipeline，从而让当前 overlay 装配路径直接获得 throttle 扇区 + steering 弧带 + 红色游标的统一绘制能力。
final class SteeringIndicatorMetalRenderer: MetalComposableRenderer {
    private let drivingInputHUDMetalPipeline: DrivingInputHUDMetalPipeline

    init?(device: MTLDevice) {
        guard let drivingInputHUDMetalPipeline = DrivingInputHUDMetalPipeline(device: device) else {
            return nil
        }

        self.drivingInputHUDMetalPipeline = drivingInputHUDMetalPipeline
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        drivingInputHUDMetalPipeline.encode(
            drivingInputHUD: pendingFrame.drivingInputHUD,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

这里真实完成的是“兼容接入”，而不是“正式迁移命名”：

1. 现有 iOS overlay 装配点此阶段不用改名，也能直接走统一 HUD pipeline。
2. 阶段4还可以继续把 renderer 名称、实例名和 iOS 装配点整体迁移，而不会再动 GPU 逻辑。
3. 这也意味着阶段3和阶段4的边界是清晰的：阶段3解决 pipeline / shader，阶段4再做 renderer / assembly 的正式替换。

## 阶段3完成后的系统状态

从当前实现看，阶段3已经正式达成计划目标：

1. GPU 侧已经从 steering-only 进化为统一的 `DrivingInputHUD` pipeline / shader。
2. steering 弧带、throttle 背景扇区、throttle 前景扇区与红色三角游标已经进入同一条 overlay 绘制链。
3. 当前旧 renderer 名称仍保留，只是为了避免阶段3和阶段4混在一起；这不是结构退回，而是有意识地分阶段迁移。

因此，阶段4开始时可以直接专注做 `DrivingInputHUDMetalRenderer` 和 iOS overlay 组装点的正式替换，而不用再回头改 shader 或 pipeline。

## 验证结果

```bash
# 文件路径: 阶段3验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift", "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift", "GameEngine_Ver_2/Shaders/DrivingInputHUD.metal"])
# 功能说明: 检查本轮新增 pipeline / shader 与 renderer 接线是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift -> 无新增问题
GameEngine_Ver_2/Shaders/DrivingInputHUD.metal -> 无新增问题
```

```bash
# 文件路径: 项目根目录（阶段3构建回归）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build && xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认新增的 `DrivingInputHUDMetalPipeline.swift` 与 `DrivingInputHUD.metal` 已被工程纳入编译，且新的 Metal shader 函数名能被默认 library 正常解析；同一次构建日志中出现了两次 “BUILD SUCCEEDED”。
Result: iOS Simulator Debug build succeeded
Result: macOS Debug build succeeded
```

## 当前工作区结论

- 生成本记录前，阶段3源码 worktree 包含 `1` 个已跟踪文件修改和 `2` 个未跟踪新文件。
- 本轮新增的记录文件是 `commit_records/20260421_152755_stage3_driving_input_hud_unified_metal_pipeline_and_shader.md`。
- 生成本记录后，工作区会额外出现这个新的未跟踪 markdown 记录文件。
- 本轮没有提交代码。
