# 20260421_142710_stage1_driving_input_hud_contract_and_snapshot

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段1：扩展 render contract，并由 assembler 发布统一 HUD 快照”实施后，工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_142710` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮阶段1开始前的 `git status --short`、当前 `git status --short`、本轮相关路径的 `git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `5` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（阶段1实施前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 阶段1开工前工作树为空，因此下面记录的源码 changes 可以直接视为本轮阶段1本身的真实增量。
# [无输出]
```

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段1源码修改在生成 markdown 记录前的真实工作树状态。
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
 M GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
```

```bash
# 文件路径: 项目根目录（阶段1源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift" "GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift"
# 功能说明: 统计本轮阶段1的真实源码增量规模，确认这一步主要在 contract、assembler 和旧 steering 渲染链的兼容接线上。
 .../Engine/Racing/RacingSceneAssembler.swift        |  9 +++++----
 .../Metal/SteeringIndicatorMetalPipeline.swift      |  4 ++--
 .../Metal/SteeringIndicatorMetalRenderer.swift      |  8 ++++----
 .../Runtime/Rendering/RenderFrameSnapshot.swift     | 21 +++++++++++----------
 .../Runtime/Rendering/SteeringIndicatorLayout.swift |  4 ++--
 5 files changed, 24 insertions(+), 22 deletions(-)
```

从当前 changes 看，这一轮不是开始画油门扇形，而是先把 renderer-facing contract 从 steering-only 升级为统一的 `DrivingInputHUD`，同时让现有 steering 渲染链继续沿旧路径空跑：

- 用新的 `RenderDrivingInputHUDSnapshot` 替换旧的 `RenderSteeringIndicatorSnapshot`
- 用新的 `RenderFrameSnapshot.drivingInputHUD` 替换旧的 `steeringIndicator`
- `RacingSceneAssembler` 正式发布 steering + throttle 两个 HUD 输入
- 现有 `SteeringIndicator` 布局、pipeline、renderer 先切到新快照类型，但仍只消费 `steeringInput`

本轮刻意不做的是：

- 不修改 `SteeringIndicator.metal`
- 不开始绘制油门扇形
- 不修改 `iOSViewController.swift`
- 不清理 steering-only 的文件名和类型名

## 1. `RenderFrameSnapshot.swift`：render contract 从 steering-only 升级为 drivingInputHUD

在修改前，renderer-facing contract 还是 steering-only：

- 类型名是 `RenderSteeringIndicatorSnapshot`
- 只携带 `steeringInput`
- `RenderFrameSnapshot` 上的字段还是 `steeringIndicator`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderSteeringIndicatorSnapshot / RenderFrameSnapshot.steeringIndicator
// 修改前功能: 当前 renderer-facing contract 仍是 steering-only，尚未把 throttleInput 正式引入 DrivingInputHUD 快照。
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

struct RenderFrameSnapshot: Equatable {
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil
    var predictedTrajectory: RenderPredictedTrajectorySnapshot? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderDrivingInputHUDSnapshot / RenderFrameSnapshot.drivingInputHUD
// 修改后功能: 用统一 DrivingInputHUD contract 替换 steering-only contract，把 steeringInput 与 throttleInput 一起发布给 renderer。
struct RenderDrivingInputHUDSnapshot: Equatable {
    var steeringInput: Float
    var throttleInput: Float
}

struct RenderFrameSnapshot: Equatable {
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var drivingInputHUD: RenderDrivingInputHUDSnapshot? = nil
    var predictedTrajectory: RenderPredictedTrajectorySnapshot? = nil
}
```

这一步真实收住了两个边界：

1. 从阶段1开始，renderer-facing HUD contract 的正式名字已经不再是 steering-only。
2. `throttleInput` 已经进入 snapshot，但当前旧的 steering-only renderer 还只是临时消费其中的 steering slice。

## 2. `RacingSceneAssembler.swift`：由 assembler 正式发布 steering + throttle 的统一 HUD 快照

在修改前，`RacingSceneAssembler` 还是把 `steeringIndicatorSnapshot(from:)` 填到 `RenderFrameSnapshot.steeringIndicator`，虽然阶段0已经有 `DrivingInputHUDInputs` 中间层，但输出仍然是旧 contract。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / steeringIndicatorSnapshot(from:)
// 修改前功能: assembler 虽然已收口 steering / throttle 输入源，但发布给 renderer 的仍然是 steering-only snapshot。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        // ... existing mesh instances ...
    ],
    raceHUD: raceHUDSnapshot(from: world),
    steeringIndicator: steeringIndicatorSnapshot(from: world),
    predictedTrajectory: predictedTrajectorySnapshot(from: world),
    triangle: nil
)

private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
    let inputs = drivingInputHUDInputs(from: world)
    return RenderSteeringIndicatorSnapshot(
        steeringInput: inputs.steeringInput
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / drivingInputHUDSnapshot(from:)
// 修改后功能: assembler 现在正式把 steering + throttle 一起装配成 RenderDrivingInputHUDSnapshot，并发布到 RenderFrameSnapshot.drivingInputHUD。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        // ... existing mesh instances ...
    ],
    raceHUD: raceHUDSnapshot(from: world),
    drivingInputHUD: drivingInputHUDSnapshot(from: world),
    predictedTrajectory: predictedTrajectorySnapshot(from: world),
    triangle: nil
)

private func drivingInputHUDSnapshot(from world: RaceWorld) -> RenderDrivingInputHUDSnapshot {
    let inputs = drivingInputHUDInputs(from: world)
    return RenderDrivingInputHUDSnapshot(
        steeringInput: inputs.steeringInput,
        throttleInput: inputs.throttleInput
    )
}
```

这里真实发生的变化是：

1. `RacingSceneAssembler` 已经从“发布 steering slice”升级为“发布统一 DrivingInputHUD snapshot”。
2. `throttleInput` 不再只是 assembler 内部收口的中间值，而是正式进入 renderer-facing contract。
3. 阶段1完成后，后续布局和 GPU 就不需要再去回头改 assembler 的发布路径。

## 3. `SteeringIndicatorLayout.swift`：现有 steering 布局链切到新快照类型

在修改前，`SteeringIndicatorLayoutResolver.resolve(...)` 的输入还是旧的 `RenderSteeringIndicatorSnapshot`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: SteeringIndicatorLayoutResolver.resolve(...)
// 修改前功能: 现有 steering 布局链仍然绑定在 steering-only snapshot 类型上。
static func resolve(
    indicator: RenderSteeringIndicatorSnapshot,
    presentation: PresentationState,
    viewportLayout: ViewportLayout
) -> SteeringIndicatorResolvedLayout? {
    // ...
    let steeringInput = clamped(CGFloat(indicator.steeringInput), min: -1, max: 1)
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: SteeringIndicatorLayoutResolver.resolve(...)
// 修改后功能: 让现有 steering 布局链切到统一 DrivingInputHUD 快照类型，但本阶段仍只消费 steeringInput。
static func resolve(
    drivingInputHUD: RenderDrivingInputHUDSnapshot,
    presentation: PresentationState,
    viewportLayout: ViewportLayout
) -> SteeringIndicatorResolvedLayout? {
    // ...
    let steeringInput = clamped(CGFloat(drivingInputHUD.steeringInput), min: -1, max: 1)
    // ...
}
```

这一步的目的不是改变布局，而是先把当前 steering-only 布局链迁移到新的 contract 入口上，为阶段2继续扩统一布局打基础。

## 4. `SteeringIndicatorMetalPipeline.swift`：旧 pipeline 切到新 HUD contract，但继续只画 steering

在修改前，`SteeringIndicatorMetalPipeline.encode(...)` 接收的仍然是 `RenderSteeringIndicatorSnapshot`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: encode(...)
// 修改前功能: 现有 steering overlay pipeline 的输入仍然是 steering-only snapshot。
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
    ) else {
        return
    }
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift
// 函数/作用域: encode(...)
// 修改后功能: 让现有 steering overlay pipeline 改为接收 RenderDrivingInputHUDSnapshot，并继续只把其中的 steeringInput 下传给现有布局与绘制流程。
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
    // ...
}
```

这一步保证了阶段1不会破坏现有 steering 画面，同时把 pipeline 的输入接口先升级到统一 HUD contract。

## 5. `SteeringIndicatorMetalRenderer.swift`：旧 renderer 切到新 HUD 字段

在修改前，`SteeringIndicatorMetalRenderer` 还是从 `context.renderFrameSnapshot?.steeringIndicator` 取 pending frame，并把 `indicator` 传给 pipeline。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: PendingSteeringIndicatorMetalFrame / renderFrame(_:) / encodePendingFrame(...)
// 修改前功能: 当前 renderer 仍然绑定旧的 steeringIndicator 字段和旧 snapshot 类型。
private struct PendingSteeringIndicatorMetalFrame {
    var frameIndex: UInt64
    var indicator: RenderSteeringIndicatorSnapshot
}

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

steeringIndicatorMetalPipeline.encode(
    indicator: pendingFrame.indicator,
    presentation: envelope.presentation,
    viewportLayout: envelope.viewportLayout,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift
// 函数/作用域: PendingSteeringIndicatorMetalFrame / renderFrame(_:) / encodePendingFrame(...)
// 修改后功能: 旧 steering renderer 先切到 drivingInputHUD 字段和新 snapshot 类型，但本阶段仍沿用现有 steering-only pipeline 命名与显示内容。
private struct PendingSteeringIndicatorMetalFrame {
    var frameIndex: UInt64
    var drivingInputHUD: RenderDrivingInputHUDSnapshot
}

func renderFrame(_ context: RuntimeFrameContext) {
    guard context.presentation?.isVisible == true,
          let drivingInputHUD = context.renderFrameSnapshot?.drivingInputHUD else {
        pendingFrame = nil
        return
    }

    pendingFrame = PendingSteeringIndicatorMetalFrame(
        frameIndex: context.frameIndex,
        drivingInputHUD: drivingInputHUD
    )
}

steeringIndicatorMetalPipeline.encode(
    drivingInputHUD: pendingFrame.drivingInputHUD,
    presentation: envelope.presentation,
    viewportLayout: envelope.viewportLayout,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)
```

这一部分的真实意义是：

1. runtime renderer staging 已经从旧字段 `steeringIndicator` 切到新字段 `drivingInputHUD`。
2. `iOSViewController` 当前不用改，就能继续沿旧 steering renderer 路径工作。
3. 旧 renderer / pipeline / layout 的命名残留被刻意保留到后续阶段清理，不在阶段1抢跑重命名。

## 阶段1完成后的系统状态

从当前实现看，阶段1已经正式达成计划目标：

1. `RenderFrameSnapshot` 已经发布统一 `DrivingInputHUD` contract。
2. `RacingSceneAssembler` 已经把 `steeringInput + throttleInput` 同时发布给 renderer。
3. 现有 steering-only 渲染链虽然还没开始画 throttle，但已经全部迁移到新 contract 入口上。

因此，阶段2开始时就可以专注做“统一布局解析器里的油门扇形几何”，而不用再回头改快照字段或 assembler 输出。

## 验证结果

```bash
# 文件路径: 阶段1验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift -> 无新增问题
GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 回归确认阶段1的 render contract 升级与旧 steering 渲染链兼容接线已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段1没有破坏 macOS 目标的编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 阶段1源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 只包含 `5` 个已跟踪文件修改。
- 生成本记录后，`commit_records/20260421_142710_stage1_driving_input_hud_contract_and_snapshot.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
