# 20260420_125221_stage0_racing_world_skeleton

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 0：冻结外层边界与目录结构”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_125221` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、逐文件 `git diff --no-index --stat /dev/null ...`、新增后的当前源码，以及本轮 `xcodebuild` 构建输出，但没有直接粘贴原始 `git diff`。
- 本阶段只完成方案4的**边界冻结与骨架落地**：新增 `RacingGameEngine`、`RaceWorld`、`RacingSceneAssembler`、`RacingSystemContracts`、`OvalTrackSpecification`。没有切换 `iOSViewController` 到比赛引擎，没有接入赛道资源生成器，没有改虚拟控件，没有改 HUD 契约。
- 本轮变更全部是**新增文件**，没有修改已有 Swift 源文件；`project.pbxproj` 也没有产生 diff，实际构建通过说明当前工程的文件系统同步分组已经自动把新增 Swift 文件纳入编译。

## 当前改动概览

```bash
# 文件路径: 阶段 0 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short -- "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift" "GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift" "GameEngine_Ver_2/Engine/Racing/Systems/RacingSystemContracts.swift" "GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift"
# 功能说明: 下面是生成本记录前，与阶段 0 直接相关的当前 changes。
?? GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
?? GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
?? GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
?? GameEngine_Ver_2/Engine/Racing/Systems/RacingSystemContracts.swift
?? GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
```

```bash
# 文件路径: 阶段 0 新增文件差异统计（逐文件收集 `git diff --no-index --stat /dev/null ...` 输出后整理）
# 函数/命令: git diff --no-index --stat /dev/null "..."
# 功能说明: 下面是本轮阶段 0 新增文件的文件级增量统计；由于全是新文件，所以只有新增行数，没有删除行数。
 GameEngine_Ver_2/Engine/Racing/RaceWorld.swift                  | 56 ++++++++++++++++++++++
 GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift       | 45 ++++++++++++++++++++++
 GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift           | 41 ++++++++++++++++++++++
 GameEngine_Ver_2/Engine/Racing/Systems/RacingSystemContracts.swift | 15 +++++++++++++++
 GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift     | 30 ++++++++++++++++++++++
 5 files changed, 187 insertions(+)
```

## 1. `OvalTrackSpecification.swift`：先冻结构建期与运行时共享的赛道参数单一真相源

阶段 0 计划里明确要求：方案B的构建期赛道生成器和运行时 `RaceTrackConfiguration` 都不能各自维护一套赛道参数，否则后面 mesh 几何和计圈逻辑一定会漂移。所以第一步不是先去生成赛道，而是先把**共享规格**落成一个独立文件。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 0 之前没有“田径场赛道共享规格”这个单一真相源；构建期赛道生成器和运行时赛道逻辑还没有共同参数契约。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Shared/Racing/OvalTrackSpecification.swift
// 函数/作用域: struct OvalTrackSpecification / static let stadiumOval / var lapLength
// 修改后功能: 新增方案4阶段0共享赛道规格，用一组参数同时服务未来构建期 OBJ 生成和运行时赛道投影/计圈逻辑，避免几何与规则分叉。
import Foundation

/// Shared oval-track parameters used by both the build-time generator and the
/// runtime racing world. Stage 0 freezes this as the single source of truth so
/// later mesh generation and lap-count logic do not drift apart.
struct OvalTrackSpecification: Equatable {
    var straightLength: Float
    var turnRadius: Float
    var trackWidth: Float
    var surfaceThickness: Float
    var curbWidth: Float
    var wallPadding: Float
    var spawnProgress: Float
    var spawnLaneOffset: Float

    static let stadiumOval = OvalTrackSpecification(
        straightLength: 28,
        turnRadius: 18,
        trackWidth: 8,
        surfaceThickness: 0.25,
        curbWidth: 0.4,
        wallPadding: 1.5,
        spawnProgress: 0.02,
        spawnLaneOffset: 0
    )

    var lapLength: Float {
        (straightLength * 2) + (2 * Float.pi * turnRadius)
    }
}
```

变更说明：

- 这一步还没有生成任何赛道资源，但已经把将来“直道长度 / 弯道半径 / 赛道宽度 / 出生点进度”这些核心参数先锁成一个共享类型。
- `lapLength` 的派生值也先定义在这里，后面构建期和运行时都能共用，不用重复计算逻辑。

## 2. `RaceWorld.swift`：把方案4第一批可变世界状态正式落成类型

阶段 0 的目标不是实现比赛逻辑，而是把比赛引擎后面一定会需要的**可变世界状态容器**先建出来。也就是说，先定义“世界里有什么”，再决定“这些东西怎么更新”。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 0 之前没有方案4专属的比赛世界状态容器，正式比赛状态仍不存在独立承载点。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: enum RacePhase / struct PlayerCarState / struct RaceTrackConfiguration / struct RaceSessionState / struct RaceCameraState / struct RaceHUDState / struct RaceWorld
// 修改后功能: 新增方案4最小比赛世界状态，把玩家车、赛道、比赛流程、跟车相机、HUD 可见性这些会被 systems 更新的可变状态集中收口。
import Foundation

enum RacePhase: String, Equatable {
    case ready
    case running
    case finished
}

/// Mutable player-car state owned by the racing engine. Stage 0 keeps this
/// intentionally small so later systems can evolve the data without forcing the
/// renderer to read mutable gameplay state directly.
struct PlayerCarState: Equatable {
    var assetID: RenderMeshAssetID = .lowPolyCar1
    var transform: RenderTransform3D = .identity
    var forwardSpeedMetersPerSecond: Float = 0
    var steeringInput: Float = 0
    var throttleInput: Float = 0
    var brakeInput: Float = 0
    var wheelSpinRadians: Float = 0
    var frontWheelSteeringRadians: Float = 0
}

/// Runtime track config mirrors the shared build-time specification instead of
/// inferring race rules back from mesh triangles.
struct RaceTrackConfiguration: Equatable {
    var renderAssetID: RenderMeshAssetID = RenderMeshAssetID(rawValue: "stadium_oval_track")
    var specification: OvalTrackSpecification = .stadiumOval
    var worldTransform: RenderTransform3D = .identity
}

struct RaceSessionState: Equatable {
    var phase: RacePhase = .ready
    var completedLaps: Int = 0
    var targetLaps: Int = 5
    var elapsedTime: TimeInterval = 0
}

struct RaceCameraState: Equatable {
    var worldFollowOffset = RenderVector3(x: 0, y: 3.4, z: -8.5)
    var targetOffset = RenderVector3(x: 0, y: 1.1, z: 0)
}

struct RaceHUDState: Equatable {
    var showRestartButton = false
}

/// The racing engine owns this world as its mutable gameplay state. Systems can
/// extend it over time, while renderers continue consuming only assembled frame
/// snapshots.
struct RaceWorld: Equatable {
    var playerCar = PlayerCarState()
    var track = RaceTrackConfiguration()
    var session = RaceSessionState()
    var camera = RaceCameraState()
    var hud = RaceHUDState()
}
```

变更说明：

- `RaceTrackConfiguration` 直接持有 `OvalTrackSpecification`，把“赛道规则不从 mesh 顶点反推”这条边界先写进类型结构里。
- `RaceSessionState` 里已经把 `targetLaps = 5` 冻进默认值，和当前方案4目标一致，但真正的计圈和冻结逻辑还没实现。
- `RaceHUDState` 在阶段 0 只占位，不代表 HUD contract 已经接进 `RenderFrameSnapshot`。

## 3. `RacingSceneAssembler.swift`：先把 world -> snapshot 的正式出口单独立出来

阶段 0 计划要求 `RacingGameEngine` 不直接在 `currentRenderFrameSnapshot()` 里堆太多渲染装配细节，而是通过独立 assembler 做 world 到 snapshot 的翻译。这一步的意义不是“渲染更复杂”，而是先把后续系统扩张时最关键的边界立住。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 0 之前没有比赛世界到 `RenderFrameSnapshot` 的独立装配层，未来很容易把场景拼装逻辑继续塞回 engine。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: struct RacingSceneAssembler / func makeRenderFrameSnapshot(from:)
// 修改后功能: 新增比赛场景装配层，让 `RaceWorld` 先翻译成 renderer-facing snapshot，再交给现有 scene renderer 主链消费。
import Foundation

/// Translates immutable racing-world state into the renderer-facing scene
/// contract. Stage 0 keeps this assembly step separate so later systems can
/// grow independently from the render snapshot layout.
struct RacingSceneAssembler {
    var clearColor = RenderClearColor(
        red: 0.07,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    )

    func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
        let carPosition = world.playerCar.transform.translation
        let camera = RenderCamera3D(
            position: carPosition + world.camera.worldFollowOffset,
            target: carPosition + world.camera.targetOffset,
            up: .unitY,
            verticalFieldOfViewRadians: .pi / 4,
            nearZ: 0.1,
            farZ: 120
        )

        return RenderFrameSnapshot(
            clearColor: clearColor,
            camera: camera,
            meshInstances: [
                RenderMeshInstance(
                    assetID: world.track.renderAssetID,
                    transform: world.track.worldTransform,
                    objectOverrides: [],
                    submeshOverrides: []
                ),
                RenderMeshInstance(
                    assetID: world.playerCar.assetID,
                    transform: world.playerCar.transform,
                    objectOverrides: [],
                    submeshOverrides: []
                )
            ],
            triangle: nil
        )
    }
}
```

变更说明：

- 当前 assembler 只是最小实现：一条赛道实例、一辆车实例、一个跟车 look-at 相机。
- 这里还没有 wheel `objectOverrides`、HUD、restart button，也没有根据比赛阶段切换不同 camera 行为；这些都留给后续阶段。

## 4. `RacingSystemContracts.swift`：先定义 system-driven world 的最小协议

既然方案4决定走 system-driven world，就要在阶段 0 先把 system contract 冻下来，否则后续每加一个 system 都可能重新争夺“输入怎么拿、world 怎么改、顺序谁负责”。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/RacingSystemContracts.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 0 之前没有比赛 systems 的统一上下文和协议，方案4所需的 system-driven world 还没有正式承载点。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/RacingSystemContracts.swift
// 函数/作用域: struct RacingSystemContext / protocol RacingWorldSystem
// 修改后功能: 新增比赛 systems 的最小契约，把每帧输入和 virtual controls 包成统一上下文，并规定 system 只通过 `update(world:context:)` 修改 `RaceWorld`。
import Foundation

/// Frozen per-frame inputs for racing systems. Stage 0 keeps the contract small
/// while reserving a stable seam for later vehicle, lap, HUD, and race-flow
/// systems.
struct RacingSystemContext {
    var deltaTime: TimeInterval
    var input: InputFrame
    var virtualControls: VirtualControlsState
}

@MainActor
protocol RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext)
}
```

变更说明：

- `RacingSystemContext` 现在只装 `deltaTime`、`input` 和 `virtualControls`，还没有 overlay actions、HUD input、restart 请求等更高层语义。
- `RacingWorldSystem` 的职责在阶段 0 先故意压到最小：只允许系统改 `world`，不让系统直接输出 render snapshot。

## 5. `RacingGameEngine.swift`：把“systems 更新 world -> assembler 产出 snapshot”的总协调器落地

有了 `RaceWorld`、assembler 和 system contract，阶段 0 还需要一个真正实现 `RenderableEngineCore` 与 `VirtualControlsAwareEngineCore` 的总协调器，把方案4的组织方式正式放进 engine 层，而不是只停留在计划里。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: 文件不存在
// 修改前功能: 阶段 0 之前还没有方案4专属的比赛引擎入口；现有正式引擎路径只有 `CarPreviewEngine`。
//
// （该文件在修改前不存在）
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: final class RacingGameEngine / init(...) / update(...) / currentRenderFrameSnapshot()
// 修改后功能: 新增方案4总协调器，按固定顺序驱动 systems 更新 `RaceWorld`，再把 world 交给 `RacingSceneAssembler` 生成不可变 render snapshot。
import Foundation

@MainActor
/// Stage 0 freezes the future racing-engine ownership model: systems mutate the
/// world in order, then a separate assembler produces the immutable render
/// snapshot consumed by renderers.
final class RacingGameEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private var world: RaceWorld
    private let systems: [any RacingWorldSystem]
    private let sceneAssembler: RacingSceneAssembler

    init(
        world: RaceWorld? = nil,
        systems: [any RacingWorldSystem] = [],
        sceneAssembler: RacingSceneAssembler? = nil
    ) {
        self.world = world ?? RaceWorld()
        self.systems = systems
        self.sceneAssembler = sceneAssembler ?? RacingSceneAssembler()
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        update(deltaTime: deltaTime, input: input, virtualControls: .disabled)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        let context = RacingSystemContext(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls
        )

        for system in systems {
            system.update(world: &world, context: context)
        }
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        sceneAssembler.makeRenderFrameSnapshot(from: world)
    }
}
```

变更说明：

- 这一步没有把 `iOSViewController` 的 `makeEngineCore()` 切到 `RacingGameEngine`，只是把将来会切换过去的正式类型先建出来。
- `init` 最终用可选参数而不是直接默认值，是因为本轮构建回归里最初版本会触发新的 main actor isolation warning；阶段 0 已把这个新增 warning 顺手收掉，最终保留的是上面这个版本。

## 验证结果

```bash
# 文件路径: macOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 下面摘录的是阶段 0 新增 Racing 骨架后的 macOS 构建结果摘要，说明新增文件已经被工程自动纳入编译。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: iOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 下面摘录的是阶段 0 新增 Racing 骨架后的 iOS 构建结果摘要，说明当前 preview 路径没有被新骨架破坏。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 构建 warning 摘要（macOS / iOS）
# 函数/命令: rg "CarPreviewEngine.swift:78:42|TriangleDemoEngine.swift:24:76|TriangleDemoEngine.swift:25:47" ...
# 功能说明: 阶段 0 新增文件没有引入新的编译错误；构建里仍保留项目既有的 main actor isolation warning，不属于本轮新增问题。
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/CarPreviewEngine.swift:78:42: warning: main actor-isolated static property 'lowPolyCar1' can not be referenced from a nonisolated context
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:24:76: warning: main actor-isolated static property 'unitTriangle' can not be referenced from a nonisolated context
/Users/shaun/Library/Mobile Documents/com~apple~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:25:47: warning: main actor-isolated static property 'accent' can not be referenced from a nonisolated context
```

## 本轮结论

- 方案4阶段0需要的**比赛引擎骨架**已经真正落成源码，而不再只是计划描述。
- 本轮把“共享赛道规格 -> 可变比赛世界 -> systems 协议 -> scene assembler -> racing engine”这条内部结构一次性补齐，为后续阶段1的构建期赛道生成器和阶段2的 world/systems 扩张打好了落点。
- 本轮没有切装配、没有切 renderer、没有切输入语义，所以当前 `CarPreviewEngine` 预览链路保持原状；`xcodebuild` 两端通过也验证了这一点。
