# 20260420_211811_stage0_trajectory_prediction_configuration_boundaries

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 0：冻结边界与配置入口”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_211811` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
  - `GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/TrajectoryPredictionConfiguration.swift`
- 本轮**没有**修改任何已有 `.md` 文件，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段0记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动包含 2 个已跟踪文件修改和 1 个新的轨迹预测配置目录。
 M GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
?? GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/
```

```bash
# 文件路径: 本轮阶段0已跟踪文件差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift" "GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/TrajectoryPredictionConfiguration.swift"
# 功能说明: 统计已跟踪源码的真实增量规模；注意新建且未跟踪的配置文件不会出现在这份 diff stat 中。
 GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift   | 19 +++++++++++++++----
 .../Engine/Racing/RacingSceneAssembler.swift            |  5 ++++-
 2 files changed, 19 insertions(+), 5 deletions(-)
```

从当前 changes 看，这一轮不是开始实现预测系统或渲染管线，而是先把**轨迹预测的配置真相源**和**注入边界**定下来：

- 新增一份专用配置文件，冻结 `displayStyle` / `rangeMode` / `sampleCount` 等默认值
- 把同一份配置接入 `RacingGameEngine`
- 再把它继续传给 `RacingSceneAssembler`

也就是说，本轮解决的是：

- 轨迹预测的代码级配置以后从哪里读
- 谁持有这份配置
- 未来 `TrajectoryPredictionSystem` 与 `predictedTrajectory` scene contract 要从哪条主链拿配置

而本轮**刻意不做**的是：

- 不新增 `TrajectoryPredictionSystem`
- 不修改 `RenderFrameSnapshot`
- 不修改 `SceneMetalRenderer`
- 不改变当前赛车手感、HUD 或画面结果

## 1. `TrajectoryPredictionConfiguration.swift`：建立阶段0的单一配置真相源

在修改前，赛车模块里还没有任何轨迹预测专用配置类型。也就是说，阶段1/2/3后续要用到的“中心线/带宽区域”“固定时间窗/固定距离”等语义，还没有正式的代码入口。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/TrajectoryPredictionConfiguration.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，赛车模块尚未建立轨迹预测的代码级配置真相源。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/TrajectoryPredictionConfiguration.swift
// 函数/作用域: TrajectoryPredictionDisplayStyle / TrajectoryPredictionRangeMode / TrajectoryPredictionConfiguration
// 修改后功能: 冻结阶段0的轨迹预测配置入口，默认中心线 + 未来 0.8 秒，并保留代码级切换到 ribbon / fixedDistance 的能力。
enum TrajectoryPredictionDisplayStyle: Equatable {
    case centerLine(widthMeters: Float)
    case ribbon(widthMeters: Float)
}

enum TrajectoryPredictionRangeMode: Equatable {
    case fixedTime(seconds: Float)
    case fixedDistance(meters: Float)
}

struct TrajectoryPredictionConfiguration: Equatable {
    var isEnabled: Bool = true
    var displayStyle: TrajectoryPredictionDisplayStyle = .centerLine(widthMeters: 0.18)
    var rangeMode: TrajectoryPredictionRangeMode = .fixedTime(seconds: 0.8)
    var sampleCount: Int = 20
    var groundOffsetMeters: Float = 0.03
    var minimumVisibleSpeedMetersPerSecond: Float = 0.75
}
```

这一部分落下来的关键点是：

1. `displayStyle` 和 `rangeMode` 被正式收口成枚举，而不是未来散落成常量。
2. 默认值和计划保持一致：中心线、未来 `0.8s`、轻微贴地偏移。
3. 当前阶段只建立配置，不把这些配置接到平台设置菜单。

## 2. `RacingGameEngine.swift`：把配置入口接入引擎初始化边界

在修改前，`RacingGameEngine` 只接收 `world`、`systems`、`sceneAssembler` 三个注入点。轨迹预测相关配置还没有办法从引擎入口下传给未来的系统链或场景装配层。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: init(...) / defaultSystems()
// 修改前功能: 引擎初始化边界里还没有 trajectory prediction 配置入口，默认 systems 和 assembler 也不认识这份配置。
final class RacingGameEngine: RenderableEngineCore, RaceOverlayAwareEngineCore {
    private var world: RaceWorld
    private let systems: [any RacingWorldSystem]
    private let sceneAssembler: RacingSceneAssembler

    init(
        world: RaceWorld? = nil,
        systems: [any RacingWorldSystem]? = nil,
        sceneAssembler: RacingSceneAssembler? = nil
    ) {
        self.world = world ?? RaceWorld()
        self.systems = systems ?? Self.defaultSystems()
        self.sceneAssembler = sceneAssembler ?? RacingSceneAssembler()
    }

    private static func defaultSystems() -> [any RacingWorldSystem] {
        [
            VehicleInputMappingSystem(),
            VehicleDynamicsSystem(),
            TrackProjectionSystem(),
            LapTimingSystem(),
            RaceFlowSystem(),
            CameraSystem()
        ]
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: init(...) / defaultSystems()
// 修改后功能: 引擎入口新增 trajectoryPredictionConfiguration 注入点，并把同一份配置继续下传到默认 systems 工厂和默认 scene assembler。
final class RacingGameEngine: RenderableEngineCore, RaceOverlayAwareEngineCore {
    private var world: RaceWorld
    private let systems: [any RacingWorldSystem]
    private let sceneAssembler: RacingSceneAssembler
    private let trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration

    init(
        world: RaceWorld? = nil,
        systems: [any RacingWorldSystem]? = nil,
        sceneAssembler: RacingSceneAssembler? = nil,
        trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration? = nil
    ) {
        let resolvedTrajectoryPredictionConfiguration = trajectoryPredictionConfiguration
            ?? TrajectoryPredictionConfiguration()
        self.world = world ?? RaceWorld()
        self.trajectoryPredictionConfiguration = resolvedTrajectoryPredictionConfiguration
        self.systems = systems ?? Self.defaultSystems(
            trajectoryPredictionConfiguration: resolvedTrajectoryPredictionConfiguration
        )
        self.sceneAssembler = sceneAssembler ?? RacingSceneAssembler(
            trajectoryPredictionConfiguration: resolvedTrajectoryPredictionConfiguration
        )
    }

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
}
```

这里的真实变化是：

1. `RacingGameEngine` 现在已经能正式持有一份轨迹预测配置。
2. 默认注入路径被固定下来，后续不需要再改引擎边界。
3. 当前阶段**没有**把 `TrajectoryPredictionSystem` 加进默认 system 列表，只是先把配置接线口预留出来。
4. 这一轮还顺手把默认参数的初始化方式改成“在 `init` 体内解析默认值”，避免引入新的 actor-isolation warning。

## 3. `RacingSceneAssembler.swift`：为未来 render contract 预留同一份配置入口

在修改前，`RacingSceneAssembler` 只持有车辆资产、布局和 clear color；它并不知道未来轨迹预测需要读取什么样的显示配置。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: init(...)
// 修改前功能: scene assembler 只接收 clearColor、assetCatalog 和车辆资产相关依赖，还没有 trajectory prediction 配置入口。
struct RacingSceneAssembler {
    var clearColor = RenderClearColor(
        red: 0.07,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    )
    private let playerVehicleAssetID: RenderMeshAssetID
    private let playerVehicleLayout: VehicleMeshLayout?

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.07,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        playerVehicleAssetID: RenderMeshAssetID = .lowPolyCar1,
        assetCatalog: MeshAssetCatalog? = nil
    ) {
        self.clearColor = clearColor
        self.playerVehicleAssetID = playerVehicleAssetID
        self.playerVehicleLayout = VehicleMeshLayout.resolve(
            for: playerVehicleAssetID,
            using: assetCatalog
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: init(...)
// 修改后功能: scene assembler 新增 trajectoryPredictionConfiguration 持有点，为阶段3的 predictedTrajectory render contract 装配预留统一配置来源。
struct RacingSceneAssembler {
    var clearColor = RenderClearColor(
        red: 0.07,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    )
    private let playerVehicleAssetID: RenderMeshAssetID
    private let playerVehicleLayout: VehicleMeshLayout?
    private let trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.07,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        playerVehicleAssetID: RenderMeshAssetID = .lowPolyCar1,
        assetCatalog: MeshAssetCatalog? = nil,
        trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration = TrajectoryPredictionConfiguration()
    ) {
        self.clearColor = clearColor
        self.playerVehicleAssetID = playerVehicleAssetID
        self.playerVehicleLayout = VehicleMeshLayout.resolve(
            for: playerVehicleAssetID,
            using: assetCatalog
        )
        self.trajectoryPredictionConfiguration = trajectoryPredictionConfiguration
    }
}
```

这一部分的关键是：

1. assembler 现在已经持有未来 `predictedTrajectory` 装配所需的配置真相源。
2. 当前阶段只新增持有点，`makeRenderFrameSnapshot(from:)` 的输出内容**没有**变化。
3. 这保证了阶段0结束后，现有场景快照、HUD、方向弧都不被提前改动。

## 4. 为什么阶段0只接“配置入口”，不接“预测行为”

这次变更虽然已经把配置穿过了 `RacingGameEngine -> RacingSceneAssembler`，但还没有把它真正用到：

- 默认 systems 列表里还没有 `TrajectoryPredictionSystem`
- `RacingSceneAssembler.makeRenderFrameSnapshot(from:)` 也还没有新增 `predictedTrajectory`

这是阶段0刻意保持的边界：

1. 先冻结“谁持有配置”和“配置从哪条主链走”。
2. 再在后续阶段逐步接上共享运动学、world 状态、render contract 和 Metal pipeline。
3. 避免在一开始就把“配置入口”“预测语义”“渲染效果”三件事混在一轮里改。

## 5. 验证结果

`ReadLints` 对本轮新增/修改文件未报告新增问题。

```bash
# 文件路径: 本轮阶段0的 iOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 验证阶段0新增配置入口后，iOS Simulator Debug 仍可编译通过。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 本轮阶段0的 macOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 验证阶段0新增配置入口后，macOS Debug 仍保持 compile-clean。
** BUILD SUCCEEDED **
```

需要如实说明的是：

- 本轮中途一度引入了 `RacingGameEngine.swift` 上新的 actor-isolation warning；
- 该 warning 已在同轮通过“把默认配置解析移入 `init` 体内”修复；
- 当前构建输出里剩余的 warning 落在 `CarPreviewEngine.swift`、`TriangleDemoEngine.swift` 和 AppIntents metadata，属于既有 warning，不是本轮阶段0新增问题。

## 6. 本轮结论

阶段0本质上完成的是**轨迹预测配置边界冻结**，不是功能点开关接通。

这一轮结束后，项目已经具备：

- 一份正式的 `TrajectoryPredictionConfiguration`
- 一套从 `RacingGameEngine` 进入、再传给 `RacingSceneAssembler` 的稳定配置入口
- 不改变当前赛车行为和画面的前提下，为后续阶段1/2/3预留好接线边界

而当前仍然**没有**发生的事情是：

- 预测系统还没进 system 链
- world 里还没落预测样本
- render snapshot 里还没出现 `predictedTrajectory`
- scene renderer 里还没开始画地面预测轨迹

也就是说，这一轮是“先把接口和边界钉住”，后续阶段才会开始接真实预测逻辑和绘制逻辑。
