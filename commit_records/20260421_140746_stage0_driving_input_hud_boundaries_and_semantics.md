# 20260421_140746_stage0_driving_input_hud_boundaries_and_semantics

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段0：冻结边界与默认视觉语义”实施后，工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_140746` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段0源码修改在生成 markdown 记录前的真实工作树状态；本轮只有 3 个已跟踪源码文件处于修改状态。
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
 M GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
```

```bash
# 文件路径: 项目根目录（阶段0源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift" "GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift"
# 功能说明: 统计本轮阶段0的真实源码增量规模，确认改动只落在 render contract 注释边界、assembler 数据源收口和共享圆弧语义类型化三处。
 .../Engine/Racing/RacingSceneAssembler.swift       |  21 ++-
 .../Runtime/Rendering/RenderFrameSnapshot.swift    |  15 +-
 .../Rendering/SteeringIndicatorLayout.swift        | 165 ++++++++++++++++-----
 3 files changed, 159 insertions(+), 42 deletions(-)
```

从当前 changes 看，这一轮不是开始改 `Metal pipeline`、也不是开始画油门扇形，而是先把“统一 DrivingInputHUD”的边界和默认语义固定下来：

- `RenderFrameSnapshot` 层先明确 steering indicator 只是统一 HUD 迁移前的过渡切片
- `RacingSceneAssembler` 层先把 steering / throttle 的 HUD 数据源统一收口到 `world.playerCar`
- `SteeringIndicatorLayout` 层先把共享圆弧和油门扇形的默认几何语义正式类型化

本轮刻意不做的是：

- 不修改 `raceHUD`
- 不修改 `VirtualControlsPresentation`
- 不修改 `SteeringIndicatorMetalPipeline.swift`
- 不修改 `SteeringIndicatorMetalRenderer.swift`
- 不修改 `iOSViewController.swift`
- 不碰 3D `SceneMetalRenderer`

## 1. `RenderFrameSnapshot.swift`：先冻结统一 HUD 的 contract 边界说明

在修改前，`RenderSteeringIndicatorSnapshot` 和 `RenderFrameSnapshot.steeringIndicator` 的注释仍然把它描述成一个独立、完整的 steering-only overlay contract，语义上还没有为后续统一 `DrivingInputHUD` 迁移预留边界。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderSteeringIndicatorSnapshot / RenderFrameSnapshot.steeringIndicator
// 修改前功能: 注释仍把 steering indicator 描述为独立的 steering-only overlay contract，尚未明确它只是统一 DrivingInputHUD 迁移前的过渡切片。
/// Minimal steering-indicator payload published by the racing engine. Stage 1
/// keeps the contract focused on the normalized player steering intent so the
/// first overlay renderer can visualize left/center/right input without
/// coupling itself to wheel-angle dynamics or platform-specific control widgets.
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

/// Dedicated steering-indicator payload consumed by a future overlay
/// renderer. Stage 1 keeps it separate from raceHUD so gameplay feedback
/// such as steering intent can evolve on its own layout/render path.
var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderSteeringIndicatorSnapshot / RenderFrameSnapshot.steeringIndicator
// 修改后功能: 先把 steering indicator 的 contract 边界冻结成“统一 DrivingInputHUD 的临时 steering 切片”，避免阶段1之前就误把它当成最终形态。
/// Minimal steering-indicator payload published by the racing engine. Stage 0
/// keeps this as the temporary steering slice of a future unified driving-input
/// HUD so raceHUD, virtual-controls presentation, and 3D scene contracts can
/// stay untouched until the broader migration is ready.
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

/// Dedicated steering-indicator payload consumed by the current overlay
/// renderer. Stage 0 intentionally keeps this separate from raceHUD so the
/// upcoming driving-input HUD migration can add throttle semantics without
/// perturbing unrelated overlay or scene contracts first.
var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil
```

这一步没有改结构体字段本身，但语义上收住了两个边界：

1. 当前 `steeringIndicator` 仍然存在，但只被视为统一 HUD 迁移前的过渡 contract。
2. 阶段0明确承诺不去碰 `raceHUD`、`VirtualControlsPresentation` 和 3D scene contract。

## 2. `RacingSceneAssembler.swift`：先收口 DrivingInputHUD 的数据源

在修改前，`RacingSceneAssembler` 里只有 `steeringIndicatorSnapshot(from:)`，而且直接从 `world.playerCar.steeringInput` 取值、现场夹紧；还没有任何“统一驾驶输入 HUD 数据源”的中间收口层。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: steeringIndicatorSnapshot(from:) / clampedSteeringInput(_:)
// 修改前功能: assembler 只直接发布 steeringInput，还没有统一收口 steering + throttle 的 DrivingInputHUD 输入源。
private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
    RenderSteeringIndicatorSnapshot(
        steeringInput: clampedSteeringInput(world.playerCar.steeringInput)
    )
}

private func clampedSteeringInput(_ value: Float) -> Float {
    Swift.min(Swift.max(value, -1), 1)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: DrivingInputHUDInputs / steeringIndicatorSnapshot(from:) / drivingInputHUDInputs(from:) / clampedUnitInput(_:)
// 修改后功能: 先在 assembler 层引入统一 DrivingInputHUD 输入源，把 steering / throttle 的 HUD 数据都从 world.playerCar 收口到同一处，当前仍只发布 steering。
private struct DrivingInputHUDInputs: Equatable {
    var steeringInput: Float
    var throttleInput: Float
}

private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
    let inputs = drivingInputHUDInputs(from: world)
    return RenderSteeringIndicatorSnapshot(
        steeringInput: inputs.steeringInput
    )
}

private func drivingInputHUDInputs(from world: RaceWorld) -> DrivingInputHUDInputs {
    DrivingInputHUDInputs(
        steeringInput: clampedSteeringInput(world.playerCar.steeringInput),
        throttleInput: clampedUnitInput(world.playerCar.throttleInput)
    )
}

private func clampedUnitInput(_ value: Float) -> Float {
    Swift.min(Swift.max(value, 0), 1)
}
```

这里真实发生的变化是：

1. `steeringIndicatorSnapshot(from:)` 虽然还只返回 steering，但已经不再直接从 `world.playerCar` 取值，而是改为走统一的 `DrivingInputHUDInputs`。
2. `throttleInput` 作为未来油门扇形的数据源，已经在 assembler 层正式收口，并且与 steering 一样先做 clamp。
3. 当前渲染输出仍不变，这一步只是把未来阶段1的 contract 扩展风险前置化解掉。

## 3. `SteeringIndicatorLayout.swift`：把共享圆弧和油门扇形默认语义正式类型化

在修改前，`SteeringIndicatorLayoutResolver` 是一个 steering-only 的布局解析器；共享圆弧几何并没有独立类型，油门扇形的默认位置、填充方向、内侧关系也都还没有正式数据结构去表达。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: SteeringIndicatorResolvedLayout / SteeringIndicatorLayoutResolver.resolve(...)
// 修改前功能: 布局层还是 steering-only 结构，圆弧几何没有独立共享类型，油门扇形的默认语义也没有被正式类型化。
struct SteeringIndicatorResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var arcCenter: CGPoint
    var arcRadius: CGFloat
    var arcThickness: CGFloat
    var arcStartAngleRadians: CGFloat
    var arcEndAngleRadians: CGFloat
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
}

enum SteeringIndicatorLayoutResolver {
    private static let topCenterAngleRadians: CGFloat = -.pi / 2
    private static let arcSweepRadians: CGFloat = (.pi * 2) / 3

    static func resolve(
        indicator: RenderSteeringIndicatorSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> SteeringIndicatorResolvedLayout? {
        // ... 直接在 resolve 里推导 arcCenter / arcRadius / arcStartAngleRadians / arcEndAngleRadians ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: DrivingInputHUDSharedArcGeometry / DrivingInputHUDSemantics / DrivingInputHUDThrottleSectorSemantics / SteeringIndicatorResolvedLayout / SteeringIndicatorLayoutResolver.resolve(...) / sharedArcGeometry(...)
// 修改后功能: 先把统一 DrivingInputHUD 要共享的圆弧几何、默认 steering 语义和油门扇形默认语义正式类型化，现有 steering 布局改为复用这套共享事实源。
struct DrivingInputHUDSharedArcGeometry: Equatable {
    var center: CGPoint
    var radius: CGFloat
    var thickness: CGFloat
    var startAngleRadians: CGFloat
    var endAngleRadians: CGFloat
    var sweepRadians: CGFloat
}

struct DrivingInputHUDSharedArcSemantics: Equatable {
    var topCenterAngleRadians: CGFloat = -.pi / 2
    var sweepRadians: CGFloat = (.pi * 2) / 3
    var steeringBandThickness: CGFloat = 12
    // ... 省略宽度、边距、指示器尺寸等默认语义 ...
}

struct DrivingInputHUDThrottleSectorSemantics: Equatable {
    var placement: DrivingInputHUDThrottleSectorPlacement = .insideSharedArc
    var fillDirection: DrivingInputHUDThrottleFillDirection = .radialOutward
    var showsBackgroundSector: Bool = true
    var radialInsetFromSteeringArcPoints: CGFloat = 6
    var minimumSectorThicknessPoints: CGFloat = 16
    var maximumSectorThicknessRatio: CGFloat = 0.36
    var backgroundAlpha: CGFloat = 0.16
    var foregroundAlpha: CGFloat = 0.88
}

struct DrivingInputHUDSemantics: Equatable {
    var sharedArc = DrivingInputHUDSharedArcSemantics()
    var throttleSector = DrivingInputHUDThrottleSectorSemantics()

    static let racingDefault = DrivingInputHUDSemantics()
}

struct SteeringIndicatorResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat

    var arcCenter: CGPoint { sharedArcGeometry.center }
    var arcRadius: CGFloat { sharedArcGeometry.radius }
    var arcThickness: CGFloat { sharedArcGeometry.thickness }
    var arcStartAngleRadians: CGFloat { sharedArcGeometry.startAngleRadians }
    var arcEndAngleRadians: CGFloat { sharedArcGeometry.endAngleRadians }
}

enum SteeringIndicatorLayoutResolver {
    private static let semantics = DrivingInputHUDSemantics.racingDefault

    static func resolve(
        indicator: RenderSteeringIndicatorSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> SteeringIndicatorResolvedLayout? {
        // ... steering 现有布局逻辑继续存在，但圆弧几何改为走 sharedArcGeometry(...) ...
    }
}
```

这一部分是阶段0真正的核心落点：

1. `DrivingInputHUDSharedArcGeometry` 把“同圆心、同起止角、同扫角”的共享圆弧几何正式类型化了。
2. `DrivingInputHUDThrottleSectorSemantics` 把阶段0计划里约定的默认油门扇形语义先冻结下来：
   - 位于 steering 弧内侧
   - 默认有背景扇区
   - 默认沿半径方向向外填充
3. `SteeringIndicatorResolvedLayout` 现在已经改为建立在共享圆弧几何之上，后续油门扇形无需再复制一套圆弧推导公式。
4. 当前 steering 现有渲染代码依然可用，因为 `arcCenter` / `arcRadius` / `arcStartAngleRadians` / `arcEndAngleRadians` 继续通过计算属性对外暴露。

## 4. 阶段0里出现的一次真实编译问题与修正

本轮第一次跑 iOS/macOS 构建时，`RacingSceneAssembler.swift` 因为在 `steeringIndicatorSnapshot(from:)` 里漏写了 `return`，导致编译失败。

出问题的中间态相当于：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: steeringIndicatorSnapshot(from:)
// 修改前功能: 引入 DrivingInputHUDInputs 后，遗漏 return，导致 Swift 编译失败。
private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
    let inputs = drivingInputHUDInputs(from: world)
    RenderSteeringIndicatorSnapshot(
        steeringInput: inputs.steeringInput
    )
}
```

随后修正为当前 worktree 中保留的版本：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: steeringIndicatorSnapshot(from:)
// 修改后功能: 显式 return steering snapshot，恢复 assembler 的正常编译与原有 steering 输出行为。
private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
    let inputs = drivingInputHUDInputs(from: world)
    return RenderSteeringIndicatorSnapshot(
        steeringInput: inputs.steeringInput
    )
}
```

也就是说，本轮阶段0除了正式代码变更外，还包含一次很小但真实发生过的编译回修；最终 worktree 中保留下来的是修正后的版本。

## 本阶段边界是否按计划收住

从当前实现看，阶段0的三个边界都已经落地：

1. 没有改 `raceHUD`
2. 没有改 `VirtualControlsPresentation`
3. 没有碰 3D `SceneMetalRenderer`

同时，默认几何语义也已经冻结：

1. steering 仍走外侧弧带 + 红色三角游标
2. throttle 扇形默认位于共享圆弧内侧
3. steering 与 throttle 将共享同一套圆弧几何事实源
4. throttle 默认语义是“背景扇区 + 前景扇区，沿半径方向填充”

## 验证结果

```bash
# 文件路径: 阶段0验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift -> 无新增问题
GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（第一次 iOS/macOS 构建）
# 函数/命令: xcodebuild ... build
# 功能说明: 阶段0首次验证时发现 RacingSceneAssembler 的 steeringIndicatorSnapshot(from:) 漏写 return，随后已回修。
Result: Build Failed
Failure: RacingSceneAssembler.swift 中 steeringIndicatorSnapshot(from:) 缺少 return
Fix: 为 RenderSteeringIndicatorSnapshot(...) 显式补上 return
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建，回修后）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 回归确认阶段0的边界冻结和共享圆弧语义类型化已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建，回修后）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段0没有破坏 macOS 目标的编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 阶段0源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 包含 `3` 个已跟踪文件修改。
- 生成本记录后，`commit_records/20260421_140746_stage0_driving_input_hud_boundaries_and_semantics.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
