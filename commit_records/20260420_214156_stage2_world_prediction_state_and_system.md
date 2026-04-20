# 20260420_214156_stage2_world_prediction_state_and_system

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 2：新增世界侧预测状态与 `TrajectoryPredictionSystem`”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_214156` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Engine/Racing/RaceWorld.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift`
  - `GameEngine_Ver_2/Engine/Racing/Systems/TrajectoryPredictionSystem.swift`
- 本轮**没有**修改任何已有 `.md` 文件，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段2记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动包含 2 个已跟踪文件修改和 1 个新的 trajectory prediction system 文件。
 M GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
 M GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
?? GameEngine_Ver_2/Engine/Racing/Systems/TrajectoryPredictionSystem.swift
```

```bash
# 文件路径: 本轮阶段2已跟踪文件差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift" "GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift" "GameEngine_Ver_2/Engine/Racing/Systems/TrajectoryPredictionSystem.swift"
# 功能说明: 统计已跟踪源码的真实增量规模；注意新建且未跟踪的 TrajectoryPredictionSystem.swift 不会出现在这份 diff stat 中。
 GameEngine_Ver_2/Engine/Racing/RaceWorld.swift        | 16 +++++++++++++++-
 GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift |  3 ++-
 2 files changed, 17 insertions(+), 2 deletions(-)
```

从当前 changes 看，这一轮不是开始装配 render contract，也不是开始画地面轨迹，而是先把**世界侧预测状态**和**系统侧预测写回路径**正式接起来：

- 在 `RaceWorld` 里新增世界侧缓存 `trajectoryPrediction`
- 新增 `TrajectoryPredictionSystem`
- 把 `TrajectoryPredictionSystem` 接入 `RacingGameEngine` 的默认系统顺序

也就是说，这次修改解决的是：

- 预测结果不再只停留在 predictor 返回值层面，而是能正式写回 `RaceWorld`
- 后续 `RacingSceneAssembler` 可以从 immutable world 里读取预测样本，而不是自己临时重算
- 系统链里已经有明确的“谁负责生产 trajectory samples”

而本轮**刻意不做**的是：

- 不修改 `RenderFrameSnapshot`
- 不修改 `RacingSceneAssembler.makeRenderFrameSnapshot(from:)`
- 不修改 `SceneMetalRenderer`
- 不新增任何 Metal pipeline 或 shader

## 1. `RaceWorld.swift`：新增世界侧 `TrajectoryPredictionState`

在修改前，`RaceWorld` 虽然已经持有：

- `playerCar`
- `trackProjection`
- `session`
- `camera`
- `hud`

但还没有任何字段可以缓存未来轨迹样本。也就是说，阶段1虽然已经有了 predictor，本轮之前依然没有地方把预测结果稳定写回世界状态。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: RaceWorld / init(...)
// 修改前功能: 赛车世界状态里尚未持有任何 trajectory prediction 结果，后续 scene assembler 也没有稳定的 world-side 读取入口。
struct RaceWorld: Equatable {
    var playerCar: PlayerCarState
    var track: RaceTrackConfiguration
    var trackProjection: TrackProjectionState
    var session: RaceSessionState
    var camera: RaceCameraState
    var hud: RaceHUDState

    init(
        playerCar: PlayerCarState? = nil,
        track: RaceTrackConfiguration = RaceTrackConfiguration(),
        trackProjection: TrackProjectionState? = nil,
        session: RaceSessionState = RaceSessionState(),
        camera: RaceCameraState = RaceCameraState(),
        hud: RaceHUDState = RaceHUDState()
    ) {
        // ... existing init logic ...
        self.hud = hud
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: TrajectoryPredictionState / RaceWorld / init(...)
// 修改后功能: 世界状态新增 trajectoryPrediction 缓存，供系统写入未来轨迹样本，后续 scene assembler 可直接消费这一份世界侧结果。
struct TrajectoryPredictionState: Equatable {
    var samples: [VehicleTrajectoryPredictionSample] = []

    var isVisible: Bool {
        !samples.isEmpty
    }
}

struct RaceWorld: Equatable {
    var playerCar: PlayerCarState
    var track: RaceTrackConfiguration
    var trackProjection: TrackProjectionState
    var session: RaceSessionState
    var camera: RaceCameraState
    var hud: RaceHUDState
    var trajectoryPrediction: TrajectoryPredictionState

    init(
        playerCar: PlayerCarState? = nil,
        track: RaceTrackConfiguration = RaceTrackConfiguration(),
        trackProjection: TrackProjectionState? = nil,
        session: RaceSessionState = RaceSessionState(),
        camera: RaceCameraState = RaceCameraState(),
        hud: RaceHUDState = RaceHUDState(),
        trajectoryPrediction: TrajectoryPredictionState = TrajectoryPredictionState()
    ) {
        // ... existing init logic ...
        self.hud = hud
        self.trajectoryPrediction = trajectoryPrediction
    }
}
```

这一部分落下来的关键点是：

1. `RaceWorld` 现在已经能正式持有未来轨迹样本。
2. `TrajectoryPredictionState` 的第一版只缓存 `samples` 和一个派生的 `isVisible` 语义，没有提前把 render-facing 字段塞进 world。
3. `RaceWorld.init(...)` 保持向后兼容，默认仍可无参生成空预测状态。

## 2. `TrajectoryPredictionSystem.swift`：新增世界侧预测生产者

在修改前，阶段1虽然已经有：

- `VehicleArcKinematics`
- `VehicleTrajectoryPredictor`

但系统链里还没有任何 `RacingWorldSystem` 去真正调用 predictor，并把结果写进 `RaceWorld`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/TrajectoryPredictionSystem.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，默认赛车系统链中尚无任何组件负责生成并写回 trajectory prediction samples。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/TrajectoryPredictionSystem.swift
// 函数/作用域: update(world:context:) / groundedTransform(for:) / groundedSamples(_:groundY:) / resolvedGroundY(for:)
// 修改后功能: 新增轨迹预测系统，按配置和当前车辆状态生成一小段未来轨迹，并把样本写回 world.trajectoryPrediction。
struct TrajectoryPredictionSystem: RacingWorldSystem {
    private let configuration: TrajectoryPredictionConfiguration
    private let predictor: VehicleTrajectoryPredictor

    init(
        configuration: TrajectoryPredictionConfiguration = TrajectoryPredictionConfiguration(),
        predictor: VehicleTrajectoryPredictor = VehicleTrajectoryPredictor()
    ) {
        self.configuration = configuration
        self.predictor = predictor
    }

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard configuration.isEnabled,
              world.session.phase != .finished else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        let resolvedSpeed = world.playerCar.forwardSpeedMetersPerSecond
        guard abs(resolvedSpeed) >= configuration.minimumVisibleSpeedMetersPerSecond,
              configuration.sampleCount > 0 else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        let groundedTransform = groundedTransform(for: world)
        let request = VehicleTrajectoryPredictionRequest(
            transform: groundedTransform,
            speedMetersPerSecond: resolvedSpeed,
            steeringRadians: world.playerCar.frontWheelSteeringRadians,
            rangeMode: configuration.rangeMode,
            sampleCount: configuration.sampleCount
        )
        let predictedSamples = predictor.predict(request: request)
        guard !predictedSamples.isEmpty else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        world.trajectoryPrediction = TrajectoryPredictionState(
            samples: groundedSamples(predictedSamples, groundY: groundedTransform.translation.y)
        )
    }
}
```

这里真实发生的变化是：

1. `TrajectoryPredictionSystem` 现在是默认系统链中的正式成员，而不是一个独立 helper。
2. 它使用的是阶段1已经收口好的 `VehicleTrajectoryPredictor`，没有再重新写一套曲线公式。
3. 当前阶段已经明确了预测可见性边界：
   - `configuration.isEnabled == false` -> 清空
   - `session.phase == .finished` -> 清空
   - 速度低于最小可见阈值 -> 清空
   - `sampleCount <= 0` 或无有效样本 -> 清空
4. 它在写回 world 前先把 transform 和 samples 贴回当前地面高度，避免后续 scene 装配前就把样本带到错误高度。

## 3. `RacingGameEngine.swift`：把 `TrajectoryPredictionSystem` 接入默认系统顺序

在修改前，`RacingGameEngine.defaultSystems(...)` 只包含：

- `VehicleInputMappingSystem`
- `VehicleDynamicsSystem`
- `TrackProjectionSystem`
- `LapTimingSystem`
- `RaceFlowSystem`
- `CameraSystem`

也就是说，即便 world 里已经有了 `trajectoryPrediction` 字段，默认系统链也不会主动去填它。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: defaultSystems(...)
// 修改前功能: 默认赛车系统顺序里还没有 trajectory prediction producer。
private static func defaultSystems(
    trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration
) -> [any RacingWorldSystem] {
    [
        VehicleInputMappingSystem(),
        VehicleDynamicsSystem(),
        TrackProjectionSystem(),
        LapTimingSystem(),
        RaceFlowSystem(),
        CameraSystem()
    ]
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: defaultSystems(...)
// 修改后功能: 默认系统顺序新增 TrajectoryPredictionSystem，并把阶段0冻结下来的配置继续下传给它。
private static func defaultSystems(
    trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration
) -> [any RacingWorldSystem] {
    [
        VehicleInputMappingSystem(),
        VehicleDynamicsSystem(),
        TrackProjectionSystem(),
        LapTimingSystem(),
        RaceFlowSystem(),
        CameraSystem(),
        TrajectoryPredictionSystem(configuration: trajectoryPredictionConfiguration)
    ]
}
```

这一部分冻结下来的事实是：

1. 预测系统已经正式进入默认赛车系统链。
2. 当前顺序被放在 `CameraSystem()` 之后，符合计划里“最后一个 system 或紧随 Camera 后”的边界。
3. 阶段0那份 `TrajectoryPredictionConfiguration` 现在已经不是“只存着不用”，而是正式下传给了一个实际工作的 world system。

## 4. 为什么阶段2只接 world / system，不接 render

这次虽然已经把预测结果正式写回 `RaceWorld`，但它还没有：

- 出现在 `RenderFrameSnapshot`
- 被 `RacingSceneAssembler` 翻译成 renderer-facing contract
- 被 `SceneMetalRenderer` 画出来

这是阶段2刻意保持的边界：

1. 先确认 world 里有稳定的 trajectory samples 来源。
2. 再在阶段3把这份 world-side 结果装配成 render contract。
3. 再在后续阶段接 scene renderer 和 Metal pipeline。

这样分开后，本轮只解决“谁负责生产 trajectory samples 并保存到世界态”，不会把 render contract / Metal 可视化问题搅在一起。

## 5. 验证结果

`ReadLints` 对本轮新增/修改文件未报告新增问题。

```bash
# 文件路径: 本轮阶段2的 iOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 验证 RaceWorld / RacingGameEngine / TrajectoryPredictionSystem 都已被 iOS 目标正确编入并通过编译。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 本轮阶段2的 macOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 验证阶段2新增世界状态与预测系统后，macOS 目标仍保持 compile-clean。
** BUILD SUCCEEDED **
```

需要如实说明的是：

- 构建输出里能看到 `TrajectoryPredictionSystem.swift`、`RaceWorld.swift` 和 `RacingGameEngine.swift` 都被 Swift 编译；
- 当前构建里仍有既有 warning，主要落在 `CarPreviewEngine.swift`、`TriangleDemoEngine.swift` 和 AppIntents metadata；
- 这些 warning 不是本轮阶段2新增问题，本轮没有引入新的 lints 或编译错误。

## 6. 本轮结论

阶段2本质上完成的是：**把 trajectory prediction 从纯 helper 层正式接进 world / system 主链**。

这一轮结束后，项目已经具备：

- 一份正式的世界侧 `TrajectoryPredictionState`
- 一个默认执行的 `TrajectoryPredictionSystem`
- 一个会把 trajectory samples 写回 `world.trajectoryPrediction` 的系统链入口

而当前仍然**没有**发生的事情是：

- `RenderFrameSnapshot` 里还没有 `predictedTrajectory`
- `RacingSceneAssembler` 还没有开始翻译世界侧预测样本
- `SceneMetalRenderer` 还没有开始绘制地面轨迹

也就是说，这一轮是先把“trajectory samples 属于世界状态，并由谁负责生产”钉死；后续阶段才会把这些结果继续送进 render contract 和 scene 绘制链。
