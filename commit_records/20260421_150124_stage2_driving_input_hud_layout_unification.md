# 20260421_150124_stage2_driving_input_hud_layout_unification

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段2：抽取统一布局解析器，复用现有方向弧几何并计算油门扇形”实施后，当前工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_150124` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `2` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段2源码修改在生成 markdown 记录前的真实工作树状态；当前只有布局层与旧 steering pipeline 两个源码文件处于修改状态。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
```

```bash
# 文件路径: 项目根目录（阶段2源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift"
# 功能说明: 统计本轮阶段2的真实源码增量规模，确认主要增量集中在统一布局结果类型、统一布局解析器，以及旧 steering pipeline 对新布局结果的兼容接线。
 .../Metal/SteeringIndicatorMetalPipeline.swift     | 10 +--
 .../Rendering/SteeringIndicatorLayout.swift        | 93 ++++++++++++++++++++--
 2 files changed, 90 insertions(+), 13 deletions(-)
```

从当前 changes 看，这一轮不是开始画油门扇形，而是先把 HUD 布局事实源从“方向弧专用”提升为“方向弧 + 油门扇形共用”：

- `SteeringIndicatorLayout.swift` 不再只解 steering 几何，而是统一解出 steering + throttle 所需的共享布局数据
- `SteeringIndicatorMetalPipeline.swift` 继续保留旧的 steering-only 绘制行为，但已经切到新的统一布局结果类型

本轮刻意不做的是：

- 不修改 `SteeringIndicator.metal`
- 不开始实际绘制 throttle 扇形
- 不修改 `SteeringIndicatorMetalRenderer.swift`
- 不修改 `iOSViewController.swift`

## 1. `SteeringIndicatorLayout.swift`：把 steering-only 布局提升为统一 DrivingInputHUD 几何解析器

在修改前，这个文件虽然已经有 `DrivingInputHUDSharedArcGeometry` / `DrivingInputHUDSemantics` 等共享语义，但真正对外发布的布局结果仍然是 steering-only：

- 结果类型仍叫 `SteeringIndicatorResolvedLayout`
- 只带 `steeringInput`、方向弧几何和红色三角游标几何
- `resolve(...)` 仍只夹紧 `steeringInput`
- 还没有正式产出油门扇形的内外半径与填充比例

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: SteeringIndicatorResolvedLayout / SteeringIndicatorLayoutResolver.resolve(...)
// 修改前功能: 布局结果仍是 steering-only，只服务方向弧和红色三角游标，还没有把 throttle 扇形几何正式发布出去。
struct SteeringIndicatorResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
}

enum SteeringIndicatorLayoutResolver {
    private static let semantics = DrivingInputHUDSemantics.racingDefault

    static func resolve(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> SteeringIndicatorResolvedLayout? {
        // ... gameplay viewport / safe-area 解析逻辑 ...
        let steeringInput = clamped(CGFloat(drivingInputHUD.steeringInput), min: -1, max: 1)
        // ... 继续推导共享方向弧与红色三角游标几何 ...
        return SteeringIndicatorResolvedLayout(
            viewportFrame: viewportFrame.integral,
            layoutBounds: layoutBounds.integral,
            steeringInput: steeringInput,
            sharedArcGeometry: sharedArcGeometry,
            indicatorAngleRadians: indicatorAngleRadians,
            indicatorCenter: indicatorCenter,
            indicatorSize: indicatorSize
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: DrivingInputHUDResolvedLayout / DrivingInputHUDLayoutResolver.resolve(...) / throttleSectorGeometry(...)
// 修改后功能: 正式发布统一 DrivingInputHUD 布局结果，在共享方向弧几何之上继续解出 throttle 扇形的内外半径、填充比例和背景扇区语义。
struct DrivingInputHUDResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var throttleInput: CGFloat
    var sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
    var throttleSectorInnerRadius: CGFloat
    var throttleSectorOuterRadius: CGFloat
    var throttleFillRatio: CGFloat
    var throttleFillDirection: DrivingInputHUDThrottleFillDirection
    var showsThrottleBackgroundSector: Bool

    var throttleSectorStartAngleRadians: CGFloat {
        sharedArcGeometry.startAngleRadians
    }

    var throttleSectorEndAngleRadians: CGFloat {
        sharedArcGeometry.endAngleRadians
    }

    var throttleFilledOuterRadius: CGFloat {
        switch throttleFillDirection {
        case .radialOutward:
            throttleSectorInnerRadius + (throttleSectorThickness * throttleFillRatio)
        }
    }
}

enum DrivingInputHUDLayoutResolver {
    private static let semantics = DrivingInputHUDSemantics.racingDefault

    static func resolve(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> DrivingInputHUDResolvedLayout? {
        // ... 继续沿用 gameplay viewport / safe-area 解析逻辑 ...
        let steeringInput = clamped(CGFloat(drivingInputHUD.steeringInput), min: -1, max: 1)
        let throttleInput = clamped(CGFloat(drivingInputHUD.throttleInput), min: 0, max: 1)
        // ... 继续推导共享方向弧与红色三角游标几何 ...
        let throttleSectorGeometry = throttleSectorGeometry(sharedArcGeometry: sharedArcGeometry)

        return DrivingInputHUDResolvedLayout(
            viewportFrame: viewportFrame.integral,
            layoutBounds: layoutBounds.integral,
            steeringInput: steeringInput,
            throttleInput: throttleInput,
            sharedArcGeometry: sharedArcGeometry,
            indicatorAngleRadians: indicatorAngleRadians,
            indicatorCenter: indicatorCenter,
            indicatorSize: indicatorSize,
            throttleSectorInnerRadius: throttleSectorGeometry.innerRadius,
            throttleSectorOuterRadius: throttleSectorGeometry.outerRadius,
            throttleFillRatio: throttleInput,
            throttleFillDirection: Self.semantics.throttleSector.fillDirection,
            showsThrottleBackgroundSector: Self.semantics.throttleSector.showsBackgroundSector
        )
    }

    private static func throttleSectorGeometry(
        sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    ) -> (innerRadius: CGFloat, outerRadius: CGFloat) {
        let throttleSemantics = Self.semantics.throttleSector
        let steeringInnerRadius = max(
            sharedArcGeometry.radius - (sharedArcGeometry.thickness * 0.5),
            0
        )
        let sectorOuterRadius = max(
            steeringInnerRadius - throttleSemantics.radialInsetFromSteeringArcPoints,
            0
        )
        let preferredSectorThickness = max(
            throttleSemantics.minimumSectorThicknessPoints,
            sharedArcGeometry.radius * throttleSemantics.maximumSectorThicknessRatio
        )
        let sectorThickness = min(preferredSectorThickness, sectorOuterRadius)
        let sectorInnerRadius = max(sectorOuterRadius - sectorThickness, 0)
        return (sectorInnerRadius, sectorOuterRadius)
    }
}
```

这里真实发生的变化是：

1. 布局结果类型已经从 steering-only 的 `SteeringIndicatorResolvedLayout` 升级为统一的 `DrivingInputHUDResolvedLayout`。
2. 共享圆弧几何仍然只解一份，但现在会继续派生出 throttle 扇形的内半径、外半径、填充比例和填充方向。
3. `throttleInput` 现在在布局层被正式夹紧到 `0...1`，后续 GPU 阶段不需要重新做一遍同样的 HUD 几何推导。
4. throttle 扇形严格复用共享圆弧的 `startAngleRadians` / `endAngleRadians`，满足“同圆心、同起止角、同扫角”的阶段2目标。

## 2. `SteeringIndicatorMetalPipeline.swift`：旧 steering pipeline 切到统一布局结果类型

在修改前，旧的 `SteeringIndicatorMetalPipeline` 虽然已经接收 `RenderDrivingInputHUDSnapshot`，但内部仍然依赖 steering-only 的布局解析器和布局结果类型：

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: encode(...) / encodeArc(...) / encodeTriangle(...) / arcUniforms(...) / triangleVertices(...)
// 修改前功能: pipeline 入口虽然已切到统一 HUD 快照，但内部仍然依赖 steering-only 的布局解析器和布局结果类型。
func encode(
    drivingInputHUD: RenderDrivingInputHUDSnapshot,
    presentation: PresentationState,
    viewportLayout: ViewportLayout,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let layout = SteeringIndicatorLayoutResolver.resolve(
        drivingInputHUD: drivingInputHUD,
        presentation: presentation,
        viewportLayout: viewportLayout
    ) else {
        return
    }
}

private func encodeArc(
    layout: SteeringIndicatorResolvedLayout,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) { }

private func triangleVertices(
    for layout: SteeringIndicatorResolvedLayout,
    presentation: PresentationState
) -> [SteeringIndicatorTriangleVertex]? { }
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: encode(...) / encodeArc(...) / encodeTriangle(...) / arcUniforms(...) / triangleVertices(...)
// 修改后功能: 旧 steering pipeline 改为消费统一 DrivingInputHUD 布局结果，为阶段3接入 throttle 扇形绘制预留稳定的几何入口，同时保持现有 steering 画面不变。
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
}

private func encodeArc(
    layout: DrivingInputHUDResolvedLayout,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) { }

private func triangleVertices(
    for layout: DrivingInputHUDResolvedLayout,
    presentation: PresentationState
) -> [SteeringIndicatorTriangleVertex]? { }
```

这一部分真实完成的是“兼容接线”，而不是“视觉升级”：

1. 旧 steering pipeline 已经完全站到统一布局结果类型上。
2. `arcUniforms(...)` 和 `triangleVertices(...)` 继续只消费方向弧与红色三角相关字段，所以阶段2不会改屏幕表现。
3. 等到阶段3开始做 throttle 扇形绘制时，GPU 侧已经能直接读取统一布局中的扇形几何，而不需要再次重命名整个 CPU 布局链。

## 阶段2完成后的系统状态

从当前实现看，阶段2已经正式达成计划目标：

1. 统一 HUD 的布局事实源已经从“方向弧专用”提升为“方向弧 + 油门扇形共用”。
2. 共享方向弧几何仍然只有一套，throttle 扇形不再需要未来在 GPU 侧临时复制一遍圆弧推导公式。
3. 现有 steering renderer / pipeline 仍保持旧视觉输出，因此阶段2只解决结构和几何边界，不混入颜色或扇形视觉试错。

因此，阶段3开始时可以直接专注做 `Metal pipeline / shader` 的统一化和 throttle 扇形绘制，而不用回头再改布局 contract。

## 验证结果

```bash
# 文件路径: 阶段2验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift", "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift"])
# 功能说明: 检查本轮修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（阶段2构建回归）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build && xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认统一布局结果类型替换没有破坏 iOS / macOS 编译路径；同一次构建日志中出现了两次 “BUILD SUCCEEDED”。
Result: iOS Simulator Debug build succeeded
Result: macOS Debug build succeeded
```

## 当前工作区结论

- 生成本记录前，阶段2源码 worktree 只包含 `2` 个已跟踪文件修改。
- 本轮新增的记录文件是 `commit_records/20260421_150124_stage2_driving_input_hud_layout_unification.md`。
- 生成本记录后，工作区会额外出现这个新的未跟踪 markdown 记录文件。
- 本轮没有提交代码。
