# 20260420_215136_stage3_render_contract_and_assembler_translation

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 3：扩展 render contract，并由 assembler 做 renderer-facing 翻译”实施后，工作区里实际保留下来的改动与验证结果。
- 文件名前缀时间戳 `20260420_215136` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `2` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
- 生成本记录后，工作区会额外新增当前这份 markdown 记录文件；本轮没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段3源码修改在生成 markdown 记录前的真实工作树状态。
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
```

```bash
# 文件路径: 项目根目录（阶段3源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift"
# 功能说明: 统计本轮阶段3实际源码增量规模，确认改动只集中在 render contract 和 assembler 两个文件。
 .../Engine/Racing/RacingSceneAssembler.swift       | 90 ++++++++++++++++++++++
 .../Runtime/Rendering/RenderFrameSnapshot.swift    | 31 ++++++++
 2 files changed, 121 insertions(+)
```

从当前 changes 看，这一轮不是开始接 `TrajectoryPredictionPipeline`，也不是开始写 shader，而是先把“地面轨迹预测”冻结成正式的 renderer-facing scene contract：

- 在 `RenderFrameSnapshot` 中新增独立的 `predictedTrajectory` contract
- 在 `RacingSceneAssembler` 中新增 world -> render 的翻译函数
- 明确 `rangeMode` 只停留在 gameplay/prediction 层，不泄漏到 renderer
- 预先补齐后续 renderer 会直接消费的字段：`style`、`groundOffsetMeters`、`normalizedAge`、`forward`

本轮刻意不做的事情有：

- 不改 `RaceWorld`
- 不改 `TrajectoryPredictionSystem`
- 不改 `SceneMetalRenderer`
- 不新增任何 Metal pipeline 或 shader

## 1. `RenderFrameSnapshot.swift`：冻结 predicted trajectory 的 render-facing contract

在修改前，`RenderFrameSnapshot` 已经有：

- `camera`
- `meshInstances`
- `raceHUD`
- `steeringIndicator`

但还没有任何字段承载“地面轨迹预测”的 immutable scene payload。也就是说，world 虽然在阶段2已经能缓存 `trajectoryPrediction.samples`，renderer 侧仍没有正式的 snapshot contract 可以消费它。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderSteeringIndicatorSnapshot / RenderFrameSnapshot
// 修改前功能: scene snapshot 还没有 predicted trajectory contract，renderer 侧没有稳定字段接收未来轨迹样本。
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderPredictedTrajectoryStyle / RenderPredictedTrajectorySample / RenderPredictedTrajectorySnapshot / RenderFrameSnapshot
// 修改后功能: 正式新增 predictedTrajectory 的 renderer-facing contract，把显示风格、样本、地面抬升量冻结进 immutable scene snapshot。
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

enum RenderPredictedTrajectoryStyle: Equatable {
    case centerLine(widthMeters: Float)
    case ribbon(widthMeters: Float)
}

struct RenderPredictedTrajectorySample: Equatable {
    var worldPosition: RenderVector3
    var forward: RenderVector3
    var normalizedAge: Float
}

struct RenderPredictedTrajectorySnapshot: Equatable {
    var samples: [RenderPredictedTrajectorySample]
    var style: RenderPredictedTrajectoryStyle
    var groundOffsetMeters: Float
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil
    var predictedTrajectory: RenderPredictedTrajectorySnapshot? = nil
    var triangle: RenderTrianglePrimitive? = nil
}
```

这一部分落下来的关键点是：

1. `RenderPredictedTrajectoryStyle` 只保留 renderer 真正需要的视觉样式，不携带 `fixedTime` / `fixedDistance` 这样的 gameplay 范围策略。
2. `RenderPredictedTrajectorySample` 不直接暴露 world 里的 `VehicleTrajectoryPredictionSample`，而是翻译成 renderer-facing 的 `worldPosition + forward + normalizedAge`。
3. `RenderPredictedTrajectorySnapshot` 把后续 pipeline 需要的公共字段先冻结下来：样本数组、宽度/样式、地面偏移。
4. `RenderFrameSnapshot.predictedTrajectory` 与 `meshInstances`、`raceHUD`、`steeringIndicator` 并列存在，说明这是一条独立 scene primitive/render pass seam，而不是伪装成 mesh instance。

## 2. `RacingSceneAssembler.swift`：把 world 侧预测结果翻译成 render snapshot

在修改前，`RacingSceneAssembler.makeRenderFrameSnapshot(from:)` 只负责装配：

- 赛道 mesh
- 车辆 mesh
- `raceHUD`
- `steeringIndicator`

它不会读取 `world.trajectoryPrediction`，也没有任何 helper 把 gameplay-side samples 翻译成 renderer-facing snapshot。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / steeringIndicatorSnapshot(from:) / clampedSteeringInput(_:)
// 修改前功能: assembler 只装配车辆、赛道、HUD 和 steering indicator，尚未把 world.trajectoryPrediction 翻译成 render contract。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            // ... existing track / car mesh instances ...
        ],
        raceHUD: raceHUDSnapshot(from: world),
        steeringIndicator: steeringIndicatorSnapshot(from: world),
        triangle: nil
    )
}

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
// 函数/作用域: makeRenderFrameSnapshot(from:) / predictedTrajectorySnapshot(from:) / renderPredictedTrajectorySamples(from:) / renderPredictedTrajectoryStyle(from:) / normalizedTrajectoryAge(...) / predictedTrajectoryForwardVector(from:) / clampedUnitValue(_:)
// 修改后功能: assembler 读取 world.trajectoryPrediction，并把 gameplay-side 预测样本翻译成 renderer-facing snapshot，同时补齐 style、groundOffset 和 normalizedAge。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            // ... existing track / car mesh instances ...
        ],
        raceHUD: raceHUDSnapshot(from: world),
        steeringIndicator: steeringIndicatorSnapshot(from: world),
        predictedTrajectory: predictedTrajectorySnapshot(from: world),
        triangle: nil
    )
}

private func predictedTrajectorySnapshot(
    from world: RaceWorld
) -> RenderPredictedTrajectorySnapshot? {
    guard trajectoryPredictionConfiguration.isEnabled,
          world.trajectoryPrediction.isVisible else {
        return nil
    }

    let samples = renderPredictedTrajectorySamples(from: world.trajectoryPrediction.samples)
    guard !samples.isEmpty else {
        return nil
    }

    return RenderPredictedTrajectorySnapshot(
        samples: samples,
        style: renderPredictedTrajectoryStyle(
            from: trajectoryPredictionConfiguration.displayStyle
        ),
        groundOffsetMeters: max(trajectoryPredictionConfiguration.groundOffsetMeters, 0)
    )
}

private func renderPredictedTrajectorySamples(
    from worldSamples: [VehicleTrajectoryPredictionSample]
) -> [RenderPredictedTrajectorySample] {
    guard !worldSamples.isEmpty else {
        return []
    }

    let totalElapsedTimeSeconds = max(worldSamples.last?.elapsedTimeSeconds ?? 0, 0)
    let lastSampleIndex = max(worldSamples.count - 1, 0)

    return worldSamples.enumerated().map { index, sample in
        RenderPredictedTrajectorySample(
            worldPosition: sample.transform.translation,
            forward: predictedTrajectoryForwardVector(from: sample.transform),
            normalizedAge: normalizedTrajectoryAge(
                for: sample,
                sampleIndex: index,
                lastSampleIndex: lastSampleIndex,
                totalElapsedTimeSeconds: totalElapsedTimeSeconds
            )
        )
    }
}

private func renderPredictedTrajectoryStyle(
    from displayStyle: TrajectoryPredictionDisplayStyle
) -> RenderPredictedTrajectoryStyle {
    switch displayStyle {
    case .centerLine(let widthMeters):
        return .centerLine(widthMeters: max(widthMeters, 0.01))
    case .ribbon(let widthMeters):
        return .ribbon(widthMeters: max(widthMeters, 0.01))
    }
}

private func normalizedTrajectoryAge(
    for sample: VehicleTrajectoryPredictionSample,
    sampleIndex: Int,
    lastSampleIndex: Int,
    totalElapsedTimeSeconds: Float
) -> Float {
    if totalElapsedTimeSeconds > 0 {
        return clampedUnitValue(sample.elapsedTimeSeconds / totalElapsedTimeSeconds)
    }

    guard lastSampleIndex > 0 else {
        return 1
    }

    return clampedUnitValue(Float(sampleIndex) / Float(lastSampleIndex))
}

private func predictedTrajectoryForwardVector(
    from transform: RenderTransform3D
) -> RenderVector3 {
    let yawRadians = transform.rotationEulerRadians.y
    return RenderVector3(
        x: cos(yawRadians),
        y: 0,
        z: -sin(yawRadians)
    )
}

private func clampedUnitValue(_ value: Float) -> Float {
    Swift.min(Swift.max(value, 0), 1)
}
```

这里真实发生的变化是：

1. `makeRenderFrameSnapshot(from:)` 现在开始正式发布 `predictedTrajectory`，但发布的是 assembler 翻译后的 render contract，而不是 world 原始结构。
2. `predictedTrajectorySnapshot(from:)` 明确了可见性边界：配置关闭或 `world.trajectoryPrediction.isVisible == false` 时直接返回 `nil`。
3. `renderPredictedTrajectorySamples(from:)` 把 world 样本翻译成 renderer 样本，并补齐：
   - `worldPosition`
   - `forward`
   - `normalizedAge`
4. `renderPredictedTrajectoryStyle(from:)` 明确只把 `displayStyle` 传给 renderer，且把宽度收口到 `>= 0.01`，避免后续 pipeline 收到非法线宽。
5. `groundOffsetMeters` 在 assembler 里统一收口到非负值，后续 renderer 可以直接把这份值用于顶点抬升，而不用再次理解 gameplay 配置。
6. `normalizedTrajectoryAge(...)` 提供了“样本衰减或等价字段”的第一版语义：优先按总预测时间归一化；如果时间不可用，则退回按样本索引归一化。
7. `predictedTrajectoryForwardVector(from:)` 把每个样本的 yaw 翻译成地面平面内的前向向量，为后续 center line / ribbon 两种绘制模式共享。

## 本阶段边界是否按计划收住

从当前实现看，阶段3的三个边界都已经落地：

1. world 里仍然只保存 gameplay-side 的 `TrajectoryPredictionState`
2. render snapshot 里新增的是 immutable 的 `RenderPredictedTrajectorySnapshot`
3. renderer 不会直接看到 `TrajectoryPredictionRangeMode`、`VehicleTrajectoryPredictionSample`、`TrajectoryPredictionState`

也就是说，这一轮完成后，即便 pipeline 还没接，scene snapshot 语义已经正式冻结，下一阶段可以直接接 `TrajectoryPredictionPipeline`。

## 验证结果

```bash
# 文件路径: 阶段3验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift -> 无新增问题
GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 回归确认阶段3的 render contract 与 assembler 翻译已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段3没有破坏 macOS 目标的编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 阶段3源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 只包含 `2` 个已跟踪文件修改。
- 生成本记录后，`commit_records/20260420_215136_stage3_render_contract_and_assembler_translation.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
