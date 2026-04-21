# 20260421_170739_stage5_driving_input_hud_cleanup_and_validation

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段5：清理、兼容与回归验证”实施后，当前工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_170739` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、全局符号检索结果，以及 `xcodebuild` 构建日志，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `5` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift`
  - `GameEngine_Ver_2/Shaders/SteeringIndicator.metal`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段5源码修改在生成 markdown 记录前的真实工作树状态；当前是 4 个旧 SteeringIndicator 文件被删除，另有 1 个新的 DrivingInputHUDLayout 文件处于未跟踪状态。
 D GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
 D GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
 D GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
 D GameEngine_Ver_2/Shaders/SteeringIndicator.metal
?? GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
```

```bash
# 文件路径: 项目根目录（阶段5源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift" "GameEngine_Ver_2/Shaders/SteeringIndicator.metal"
# 功能说明: 统计本轮阶段5里已跟踪文件的差异规模。由于 `DrivingInputHUDLayout.swift` 目前仍是未跟踪新文件，这个统计只覆盖了 4 个旧 SteeringIndicator 文件的删除量。
 .../Metal/SteeringIndicatorMetalPipeline.swift     | 482 ---------------------
 .../Metal/SteeringIndicatorMetalRenderer.swift     |  57 ---
 .../Rendering/SteeringIndicatorLayout.swift        | 293 -------------
 GameEngine_Ver_2/Shaders/SteeringIndicator.metal   | 103 -----
 4 files changed, 935 deletions(-)
```

从当前 changes 看，这一轮不是继续补新功能，而是把“统一 DrivingInputHUD”在代码树层面正式收口：

- 把布局文件从旧 `SteeringIndicatorLayout.swift` 收口为新的 `DrivingInputHUDLayout.swift`
- 删除旧的 `SteeringIndicatorMetalPipeline.swift`
- 删除旧的 `SteeringIndicatorMetalRenderer.swift`
- 删除旧的 `SteeringIndicator.metal`

本轮刻意不做的是：

- 不再调整 HUD 颜色或 alpha
- 不修改 `DrivingInputHUDMetalPipeline.swift`
- 不修改 `DrivingInputHUDMetalRenderer.swift`
- 不修改 `iOSViewController.swift`
- 不扩展 brake indicator

## 1. `DrivingInputHUDLayout.swift`：把布局模块文件名从旧 steering 专用语义收口为统一 HUD 命名

在修改前，虽然文件内容已经是统一 `DrivingInputHUDResolvedLayout` / `DrivingInputHUDLayoutResolver`，但文件名仍然是旧的 `SteeringIndicatorLayout.swift`，这会继续把“当前活跃布局链”误导成 steering-only 模块。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: DrivingInputHUDResolvedLayout / DrivingInputHUDLayoutResolver.resolve(...)
// 修改前功能: 文件内容已经承载统一 DrivingInputHUD 布局事实源，但文件名仍保留旧的 SteeringIndicator 命名残留。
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
}

enum DrivingInputHUDLayoutResolver {
    static func resolve(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> DrivingInputHUDResolvedLayout? {
        // ... 统一 DrivingInputHUD 布局解析逻辑 ...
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
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
// 函数/作用域: DrivingInputHUDResolvedLayout / DrivingInputHUDLayoutResolver.resolve(...)
// 修改后功能: 把统一 HUD 的布局事实源正式迁移到 DrivingInputHUD 命名文件下，使文件名、类型名与活跃职责一致。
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
}

enum DrivingInputHUDLayoutResolver {
    static func resolve(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> DrivingInputHUDResolvedLayout? {
        // ... 统一 DrivingInputHUD 布局解析逻辑 ...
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
}
```

这一步真实发生的变化是：

1. 活跃布局模块的文件名终于和统一 HUD 语义对齐。
2. 阶段2、阶段3、阶段4已经引入的 `DrivingInputHUD*` 类型不再挂在旧 `SteeringIndicator` 文件名之下。
3. 阶段5之后，代码树层面的职责边界终于与运行时活跃链路一致。

## 2. `SteeringIndicatorMetalPipeline.swift` / `SteeringIndicatorMetalRenderer.swift` / `SteeringIndicator.metal`：彻底退出旧 steering-only 渲染链

在修改前，这三类旧文件虽然已经不再是主装配路径上的活跃实现，但它们仍然保留在代码树里：

- `SteeringIndicatorMetalPipeline.swift` 仍保存着旧 steering-only pipeline 的完整实现
- `SteeringIndicatorMetalRenderer.swift` 仍保留旧 renderer 名字，即使内部已经转接到 `DrivingInputHUDMetalPipeline`
- `SteeringIndicator.metal` 仍保留旧 steering-only shader

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: SteeringIndicatorMetalPipeline / encode(...)
// 修改前功能: 旧 steering-only pipeline 文件仍留在代码树里，虽然当前活跃链路已经切到 DrivingInputHUD，但这个历史实现仍会造成命名残留和职责混淆。
@MainActor
final class SteeringIndicatorMetalPipeline {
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
        // ... steering-only arc + triangle 编码 ...
    }
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: SteeringIndicatorMetalRenderer / encodePendingFrame(...)
// 修改前功能: 旧 renderer 文件仍然保留在代码树里，虽然内部已经转接到 DrivingInputHUDMetalPipeline，但旧命名仍然是阶段5要移除的历史残留。
@MainActor
final class SteeringIndicatorMetalRenderer: MetalComposableRenderer {
    private let drivingInputHUDMetalPipeline: DrivingInputHUDMetalPipeline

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

```metal
// 文件路径: GameEngine_Ver_2/Shaders/SteeringIndicator.metal
// 函数/作用域: steeringIndicatorArcFragmentMain / steeringIndicatorTriangleFragmentMain
// 修改前功能: 旧 steering-only shader 仍然保留在工程中，即使统一 DrivingInputHUD shader 已经成为活跃实现。
fragment float4 steeringIndicatorArcFragmentMain(
    SteeringIndicatorRasterizerData in [[stage_in]],
    constant SteeringIndicatorArcUniforms& uniforms [[buffer(0)]]
) {
    // ... steering-only 弧带距离场解析 ...
}

fragment float4 steeringIndicatorTriangleFragmentMain(
    constant SteeringIndicatorTriangleColor& color [[buffer(0)]]
) {
    return color.fillColor;
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: 已删除文件
// 修改后功能: 旧 steering-only pipeline 已从代码树中删除，活跃 GPU 链路仅保留 DrivingInputHUDMetalPipeline。
// [文件已删除]
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: 已删除文件
// 修改后功能: 旧 steering-only renderer 已从代码树中删除，活跃 overlay renderer 仅保留 DrivingInputHUDMetalRenderer。
// [文件已删除]
```

```metal
// 文件路径: GameEngine_Ver_2/Shaders/SteeringIndicator.metal
// 函数/作用域: 已删除文件
// 修改后功能: 旧 steering-only shader 已从代码树中删除，活跃 shader 仅保留 DrivingInputHUD.metal。
// [文件已删除]
```

这一轮删除的真实意义是：

1. 旧 `SteeringIndicator*` 文件不再以“历史兼容残留”的身份继续存在。
2. 当前活跃渲染链已经唯一化为 `DrivingInputHUDLayout.swift` / `DrivingInputHUDMetalPipeline.swift` / `DrivingInputHUDMetalRenderer.swift` / `DrivingInputHUD.metal`。
3. 后续如果要继续扩 brake indicator，入口会沿统一 `DrivingInputHUD*` 链扩展，而不会回头碰两套历史命名。

## 3. 阶段5后的行为边界：输入夹紧和比赛结束清零仍然由现有系统直接保证

阶段5没有改赛车逻辑，但这一步需要验证“清理旧命名”后行为边界依然成立。当前代码里，这两个边界仍然被明确保证：

修改后（输入夹紧）：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift
// 函数/作用域: update(world:context:)
// 修改后功能: 键盘与虚拟控件输入继续统一写入 playerCar，并把 steeringInput / throttleInput / brakeInput 分别夹紧到合法范围。
guard world.session.phase != .finished else {
    world.playerCar.steeringInput = 0
    world.playerCar.throttleInput = 0
    world.playerCar.brakeInput = 0
    return
}

world.playerCar.steeringInput = clamped(steering, min: -1, max: 1)
world.playerCar.throttleInput = clamped(throttle, min: 0, max: 1)
world.playerCar.brakeInput = clamped(brake, min: 0, max: 1)
```

修改后（比赛结束清零）：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift
// 函数/作用域: update(world:context:)
// 修改后功能: 比赛结束时继续把 steering / throttle / brake 与前进速度清零，确保统一 DrivingInputHUD 在 finished 态收到的是归零输入。
if world.session.phase == .finished {
    world.playerCar.steeringInput = 0
    world.playerCar.throttleInput = 0
    world.playerCar.brakeInput = 0
    world.playerCar.forwardSpeedMetersPerSecond = 0
}
```

同时，`DrivingInputHUDLayout.swift` 仍然直接把 HUD 输入收口为当前画面所需的稳定比例：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
// 函数/作用域: DrivingInputHUDLayoutResolver.resolve(...)
// 修改后功能: 布局层继续把 steeringInput 夹紧到 -1...1，把 throttleInput 夹紧到 0...1，并直接用 throttleInput 作为 throttleFillRatio。
let steeringInput = clamped(CGFloat(drivingInputHUD.steeringInput), min: -1, max: 1)
let throttleInput = clamped(CGFloat(drivingInputHUD.throttleInput), min: 0, max: 1)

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
```

这说明阶段5删掉的只是旧名字和旧文件，不是行为约束本身。

## 阶段5完成后的系统状态

从当前实现看，阶段5已经正式达成计划目标：

1. `SteeringIndicator*` 在当前源码树里已经没有残留引用。
2. 统一 DrivingInputHUD 的 contract / layout / pipeline / renderer / shader 链已经完全闭环。
3. 输入夹紧、扇形填充比例、比赛结束清零等行为边界仍然由现有逻辑直接保证。

因此，当前结果已经是一个真正统一的 `DrivingInputHUD`，而不再是旧 steering 组件上叠加的过渡方案。

## 验证结果

```bash
# 文件路径: 阶段5验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift", "GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift", "GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift", "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"])
# 功能说明: 检查阶段5清理后的统一 HUD 链是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/iOSViewController.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（阶段5构建回归）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build && xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认删除旧 SteeringIndicator 文件、引入新 DrivingInputHUDLayout 文件后，iOS / macOS 编译链仍然完整；同一次构建日志中出现了两次 “BUILD SUCCEEDED”。
Result: iOS Simulator Debug build succeeded
Result: macOS Debug build succeeded
```

```bash
# 文件路径: 阶段5构建日志摘录（DerivedData 清理旧产物）
# 函数/命令: xcodebuild 构建日志结尾片段
# 功能说明: 构建系统在本轮回归中主动移除了旧 SteeringIndicator 产物，说明旧文件已经不再是当前工程的活跃编译输入。
note: Removed stale file '.../Metal/SteeringIndicator.air'
note: Removed stale file '.../Objects-normal/arm64/SteeringIndicatorLayout.o'
note: Removed stale file '.../Objects-normal/arm64/SteeringIndicatorMetalPipeline.o'
note: Removed stale file '.../Objects-normal/arm64/SteeringIndicatorMetalRenderer.o'
** BUILD SUCCEEDED **
```

## 当前工作区结论

- 生成本记录前，阶段5源码 worktree 包含 `4` 个已跟踪文件删除和 `1` 个未跟踪新文件。
- 本轮新增的记录文件是 `commit_records/20260421_170739_stage5_driving_input_hud_cleanup_and_validation.md`。
- 生成本记录后，工作区会额外出现这个新的未跟踪 markdown 记录文件。
- 本轮没有提交代码。
