# 20260420_150857_stage4_arcade_vehicle_track_projection_scene_assembly

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 4：实现街机式单车运动、跟车相机和赛道场景装配”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_150857` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short`、`git diff --stat -- "GameEngine_Ver_2/Engine"`、逐文件 `git diff`、当前源码，以及本轮 `ReadLints` / `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本阶段完成的是：把阶段 3 已经接好的输入轴真正接进赛车引擎内部，补上街机式单车动力学、参数赛道世界投影、轻量越界约束、跟车相机，以及赛道/车模 scene assembly。
- 本阶段**没有**切换 `iOSViewController.swift` 到 `RacingGameEngine`；平台装配切换仍按计划留在阶段 7。
- 本阶段**没有**实现 5 圈计时、防抖计圈、完赛冻结和 HUD/重开按钮；这些仍然属于后续阶段 5 / 6。

## 当前改动概览

```bash
# 文件路径: 阶段 4 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与阶段 4 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/CarPreviewEngine.swift
 M GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/TrackProjectionSystem.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
?? GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 4 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine"
# 功能说明: 下面是阶段 4 已跟踪文件的增量统计；新建的 VehicleMeshLayout.swift 需要结合上面的 git status 一起看。
 GameEngine_Ver_2/Engine/CarPreviewEngine.swift     |  82 ++-------
 GameEngine_Ver_2/Engine/Racing/RaceWorld.swift     | 183 ++++++++++++++++++++-
 .../Engine/Racing/RacingSceneAssembler.swift       |  36 +++-
 .../Engine/Racing/Systems/CameraSystem.swift       |  62 ++++++-
 .../Racing/Systems/TrackProjectionSystem.swift     | 122 ++++++++++++--
 .../Racing/Systems/VehicleDynamicsSystem.swift     |  94 ++++++++++-
 6 files changed, 476 insertions(+), 103 deletions(-)
```

从当前 changes 来看，这一阶段实际涉及 `6 个已跟踪文件修改 + 1 个新文件新增`。其中新文件 `GameEngine_Ver_2/Engine/VehicleMeshLayout.swift` 是为了把车轮 object 布局推导从 `CarPreviewEngine` 内部抽出来，给 preview 与 racing 共用。

## 1. `VehicleMeshLayout.swift` + `CarPreviewEngine.swift`：抽出共享车辆 object 布局层

阶段 3 之前，车轮 object 的识别和前/后轮分组逻辑只存在于 `CarPreviewEngine` 的私有嵌套类型里。这样虽然 preview 能驱动车轮，但 `RacingSceneAssembler` 没法无复制地复用同一套规则，后面正式比赛路径就容易出现“preview 一套、racing 一套”的资产解释漂移。

### 1.1 `VehicleMeshLayout.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: 新文件（阶段 4 前不存在）
// 修改前功能: Preview 与 Racing 没有共享的车辆 object layout 推导层；车轮 objectID 推导逻辑只存在于 CarPreviewEngine 内部。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: VehicleMeshLayout.resolve(for:using:) / inferred(from:) / objectOverrides(...)
// 修改后功能: 抽出共享的车轮 object 推导与 objectOverrides 生成入口，供 preview 和 racing 共用同一套资产解释规则。
import Foundation

struct VehicleMeshLayout: Equatable {
    var frontWheelObjectIDs: [String]
    var rearWheelObjectIDs: [String]

    static func resolve(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> VehicleMeshLayout? {
        if let assetCatalog,
           let asset = try? assetCatalog.loadAsset(id: assetID.rawValue),
           let inferredLayout = inferred(from: asset) {
            return inferredLayout
        }
        return fallback(for: assetID)
    }

    static func inferred(from asset: MeshRuntimeAsset) -> VehicleMeshLayout? {
        let wheelObjects = asset.objects
            .filter { object in
                let normalizedName = "\(object.id) \(object.displayName)".lowercased()
                return normalizedName.contains("wheel") || normalizedName.contains("whell")
            }
            .sorted(by: { lhs, rhs in
                let lhsCenterX = (lhs.bounds.min.x + lhs.bounds.max.x) * 0.5
                let rhsCenterX = (rhs.bounds.min.x + rhs.bounds.max.x) * 0.5
                return lhsCenterX > rhsCenterX
            })
        // ... 以下省略无关代码 ...
    }

    func objectOverrides(
        wheelSpinRadians: Float,
        frontWheelSteeringRadians: Float
    ) -> [RenderMeshObjectOverride] {
        // ... 为前轮注入转向 + 滚动，为后轮注入滚动 ...
    }
}
```

这里的根因处理是：不再让 `RacingSceneAssembler` 去重新猜车轮 object，也不让 preview 保持一套私有 wheel layout；而是明确新增一个共享 seam，让后续赛车引擎也能沿用同一套 `LowPolyCar1` object 解释。

### 1.2 `CarPreviewEngine.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: PreviewVehicleLayout / PreviewVehiclePose.objectOverrides(for:) / makePreviewVehicleLayout(from:)
// 修改前功能: 车轮 object 的识别、前后轮分组，以及 wheel override 生成都内嵌在 preview engine 私有实现里。
final class CarPreviewEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private struct PreviewVehicleLayout {
        var frontWheelObjectIDs: [String]
        var rearWheelObjectIDs: [String]
    }

    private struct PreviewVehiclePose {
        var wheelSpinRadians: Float = 0
        var frontWheelSteeringRadians: Float = 0

        func objectOverrides(for layout: PreviewVehicleLayout?) -> [RenderMeshObjectOverride] {
            guard let layout else {
                return []
            }
            // ... 前轮/后轮 override 逻辑 ...
        }
    }

    private static func makePreviewVehicleLayout(from asset: MeshRuntimeAsset) -> PreviewVehicleLayout? {
        let wheelObjects = asset.objects
            .filter(isWheelObject)
            .sorted(by: { objectCenterX($0.bounds) > objectCenterX($1.bounds) })
        // ... 以下省略无关代码 ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: PreviewVehiclePose.objectOverrides(for:) / makePreviewAssetDescriptor(for:using:)
// 修改后功能: Preview 改为依赖共享的 VehicleMeshLayout；asset catalog 不可用时也能回退到固定 objectID 布局。
final class CarPreviewEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private struct PreviewVehiclePose {
        var wheelSpinRadians: Float = 0
        var frontWheelSteeringRadians: Float = 0

        func objectOverrides(for layout: VehicleMeshLayout?) -> [RenderMeshObjectOverride] {
            layout?.objectOverrides(
                wheelSpinRadians: wheelSpinRadians,
                frontWheelSteeringRadians: frontWheelSteeringRadians
            ) ?? []
        }
    }

    private struct PreviewAssetDescriptor {
        var previewRig: PreviewRig
        var previewVehicleLayout: VehicleMeshLayout?
    }

    private static func makePreviewAssetDescriptor(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> PreviewAssetDescriptor {
        guard let assetCatalog else {
            return PreviewAssetDescriptor(
                previewRig: PreviewRig(target: RenderVector3(x: 0, y: 0.75, z: 0), orbitRadius: 6, orbitHeight: 2.6),
                previewVehicleLayout: VehicleMeshLayout.fallback(for: assetID)
            )
        }

        let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
        return PreviewAssetDescriptor(
            previewRig: makePreviewRig(from: asset.bounds),
            previewVehicleLayout: VehicleMeshLayout.inferred(from: asset)
                ?? VehicleMeshLayout.fallback(for: assetID)
        )
    }
}
```

这一改动的实际意义是：即使阶段 7 才正式切换 iOS 装配，预览路径也已经提前收敛到与 racing 相同的车辆 object layout seam。

## 2. `VehicleDynamicsSystem.swift`：从“只转轮子”升级成街机式单车动力学

阶段 2 的 `VehicleDynamicsSystem` 只负责“把 steeringInput 映射成前轮视觉转角，并累加 wheelSpinRadians”。这能支撑 preview 风格的视觉 seam，但完全不推进车辆世界坐标，也没有 `ready -> running`、阻力、刹车和速度相关转向限幅，所以阶段 4 的“玩家真正开车沿赛道走”还站不起来。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: struct VehicleDynamicsSystem / update(world:context:)
// 修改前功能: 只更新前轮可视转角和 wheelSpinRadians，不推进车辆平移、偏航或 ready->running 状态。
struct VehicleDynamicsSystem: RacingWorldSystem {
    private let maxVisualSteeringRadians: Float = .pi / 6
    private let visualResponseRate: Float = 10
    private let wheelSpinRadiansPerMeter: Float = 1.75

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase != .finished else {
            return
        }

        let interpolationAlpha = clamped(
            Float(context.deltaTime) * visualResponseRate,
            min: 0,
            max: 1
        )
        let steeringTarget = world.playerCar.steeringInput * maxVisualSteeringRadians
        world.playerCar.frontWheelSteeringRadians = interpolated(
            from: world.playerCar.frontWheelSteeringRadians,
            to: steeringTarget,
            alpha: interpolationAlpha
        )

        let traveledDistance = world.playerCar.forwardSpeedMetersPerSecond * Float(context.deltaTime)
        world.playerCar.wheelSpinRadians = normalizedAngle(
            world.playerCar.wheelSpinRadians + (traveledDistance * wheelSpinRadiansPerMeter)
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: struct VehicleDynamicsSystem / update(world:context:)
// 修改后功能: 正式实现油门加速、刹车减速、滚阻/风阻、速度相关转向限幅、ready->running 切换，以及车辆世界空间推进。
struct VehicleDynamicsSystem: RacingWorldSystem {
    private let maxForwardAcceleration: Float = 16
    private let maxBrakeDeceleration: Float = 24
    private let rollingResistance: Float = 1.4
    private let aerodynamicDrag: Float = 0.035
    private let brakeDragGain: Float = 2.2
    private let topSpeedMetersPerSecond: Float = 32
    private let steeringWheelbaseMeters: Float = 2.55
    private let lowSpeedSteeringLimitRadians: Float = .pi / 4.8
    private let highSpeedSteeringLimitRadians: Float = .pi / 9
    // ... 以下省略其他参数 ...

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let deltaSeconds = Float(max(context.deltaTime, 0))
        guard deltaSeconds > 0 else { return }

        if world.session.phase == .ready,
           world.playerCar.throttleInput > launchThrottleThreshold {
            world.session.phase = .running
        }

        let currentSpeed = max(world.playerCar.forwardSpeedMetersPerSecond, 0)
        let speedAlpha = clamped(currentSpeed / steeringLimitBlendSpeed, min: 0, max: 1)
        let steeringLimit = interpolated(
            from: lowSpeedSteeringLimitRadians,
            to: highSpeedSteeringLimitRadians,
            alpha: speedAlpha
        )
        let steeringTarget = world.playerCar.steeringInput * steeringLimit
        // ... 先更新前轮转角 ...

        let throttleAcceleration = world.playerCar.throttleInput * maxForwardAcceleration
        let brakingDeceleration = world.playerCar.brakeInput
            * (maxBrakeDeceleration + (currentSpeed * brakeDragGain))
        let resistiveDeceleration = currentSpeed > 0.0001
            ? rollingResistance + (currentSpeed * currentSpeed * aerodynamicDrag)
            : 0
        let nextSpeed = clamped(
            currentSpeed + ((throttleAcceleration - brakingDeceleration - resistiveDeceleration) * deltaSeconds),
            min: 0,
            max: topSpeedMetersPerSecond
        )
        // ... 用转向角 + 轮距估算 yawRate，再推进世界空间 translation/yaw ...
    }
}
```

这一段是阶段 4 的核心落地：车辆不再只是“轮子在转”，而是开始拥有真正的速度、偏航和世界位置推进。

## 3. `RaceWorld.swift` + `TrackProjectionSystem.swift`：把参数赛道正式变成运行时规则层

阶段 2 虽然已经有 `RaceTrackConfiguration.pose(progress:laneOffset:)` 和 `TrackProjectionState`，但它本质上还是一个“缓存 pose 的壳”：没有把任意世界坐标投影回赛道参数，也没有越界约束和起终点相位缓存，后面的计圈/规则系统就缺少稳定依据。

### 3.1 `RaceWorld.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: TrackProjectionState / RaceWorld.init(...)
// 修改前功能: projection 只缓存基础 pose 语义；世界初始化也只是把 spawnPose 直接塞进 trackProjection。
struct TrackProjectionState: Equatable {
    var lapProgress: Float = 0
    var distanceAlongLap: Float = 0
    var lateralOffset: Float = 0
    var segment: OvalTrackSegment = .bottomStraight
    var centerlinePosition: RenderVector3 = .zero
    var forward = RenderVector3(x: 1, y: 0, z: 0)
    var outward = RenderVector3(x: 0, y: 0, z: -1)

    init() {}

    init(pose: RaceTrackPose) {
        lapProgress = pose.progress
        distanceAlongLap = pose.distanceAlongLap
        lateralOffset = pose.laneOffset
        segment = pose.segment
        centerlinePosition = pose.centerlinePosition
        forward = pose.forward
        outward = pose.outward
    }
}

struct RaceWorld: Equatable {
    init(/* ... */) {
        let spawnPose = track.defaultSpawnPose()
        // ... 以下省略无关代码 ...
        self.trackProjection = trackProjection ?? TrackProjectionState(pose: spawnPose)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: TrackProjectionState / TrackProjectionResult / RaceTrackConfiguration.project(...) / RaceWorld.init(...)
// 修改后功能: projection 从“基础 pose 缓存”升级成“正式赛道规则缓存”，并新增从世界坐标回投参数赛道的统一入口。
struct TrackProjectionState: Equatable {
    var lapProgress: Float = 0
    var distanceAlongLap: Float = 0
    var lateralOffset: Float = 0
    var clampedLateralOffset: Float = 0
    var isOutsideTrackBounds = false
    var segment: OvalTrackSegment = .bottomStraight
    var centerlinePosition: RenderVector3 = .zero
    var worldPosition: RenderVector3 = .zero
    var forward = RenderVector3(x: 1, y: 0, z: 0)
    var outward = RenderVector3(x: 0, y: 0, z: -1)
    var startFinishSignedDistance: Float = 0
    var startFinishLateralOffset: Float = 0
    var startFinishForwardAlignment: Float = 1

    init(projection: TrackProjectionResult) {
        lapProgress = projection.pose.progress
        distanceAlongLap = projection.pose.distanceAlongLap
        lateralOffset = projection.rawLateralOffset
        clampedLateralOffset = projection.clampedLateralOffset
        isOutsideTrackBounds = projection.isOutsideTrackBounds
        // ... 以下省略无关字段赋值 ...
    }
}

struct TrackProjectionResult: Equatable {
    var pose: RaceTrackPose
    var rawLateralOffset: Float
    var clampedLateralOffset: Float
    var isOutsideTrackBounds: Bool
    var startFinishSignedDistance: Float
    var startFinishLateralOffset: Float
    var startFinishForwardAlignment: Float
}

struct RaceTrackConfiguration: Equatable {
    func project(
        worldPosition: RenderVector3,
        forwardHint: RenderVector3? = nil
    ) -> TrackProjectionResult {
        let localPoint = localTrackPoint(from: worldPosition)
        let projectedSample = projectedCenterlineSample(for: localPoint)
        // ... 计算 raw/clamped lateralOffset、投影后的 pose，以及起终点门线相位 ...
    }
}

struct RaceWorld: Equatable {
    init(/* ... */) {
        let resolvedTrackProjection = trackProjection ?? TrackProjectionState(
            projection: track.project(
                worldPosition: resolvedPlayerCar.transform.translation,
                forwardHint: forwardVector(from: resolvedPlayerCar.transform)
            )
        )
        self.trackProjection = resolvedTrackProjection
    }
}
```

这意味着后续阶段 5 的计圈系统，不需要反推 mesh 顶点，也不需要自己再做一份局部投影数学，直接可以消费 `TrackProjectionState` 的正式缓存。

### 3.2 `TrackProjectionSystem.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/TrackProjectionSystem.swift
// 函数/作用域: struct TrackProjectionSystem / update(world:context:)
// 修改前功能: 只根据已有 lapProgress/lateralOffset 重建 pose；ready 且静止时把车吸回 spawnPose，没有真正做世界空间投影。
struct TrackProjectionSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let pose = world.track.pose(
            progress: world.trackProjection.lapProgress,
            laneOffset: world.trackProjection.lateralOffset
        )
        world.trackProjection = TrackProjectionState(pose: pose)

        guard world.session.phase == .ready,
              abs(world.playerCar.forwardSpeedMetersPerSecond) < 0.0001 else {
            return
        }

        world.playerCar.transform.translation = pose.worldPosition
        world.playerCar.transform.rotationEulerRadians.y = pose.yawRadians
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/TrackProjectionSystem.swift
// 函数/作用域: struct TrackProjectionSystem / update(world:context:) / applyTrackConstraints(...)
// 修改后功能: 根据车辆当前世界位置实时投影回参数赛道，并在越界时执行夹回赛道带、减速、回正朝向的轻量墙体约束。
struct TrackProjectionSystem: RacingWorldSystem {
    private let wallRecoveryBlendMin: Float = 0.2
    private let wallRecoveryBlendMax: Float = 0.65
    private let wallMinimumSpeedMultiplier: Float = 0.18

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let forwardHint = trackForwardVector(
            yawRadians: world.playerCar.transform.rotationEulerRadians.y
        )
        let projection = world.track.project(
            worldPosition: world.playerCar.transform.translation,
            forwardHint: forwardHint
        )
        world.trackProjection = TrackProjectionState(projection: projection)

        guard world.session.phase == .ready,
              abs(world.playerCar.forwardSpeedMetersPerSecond) < 0.0001 else {
            applyTrackConstraints(
                to: &world.playerCar,
                track: world.track,
                projection: projection
            )
            return
        }

        let spawnPose = world.track.defaultSpawnPose()
        world.playerCar.transform.translation = spawnPose.worldPosition
        world.playerCar.transform.rotationEulerRadians.y = spawnPose.yawRadians
    }

    private func applyTrackConstraints(
        to playerCar: inout PlayerCarState,
        track: RaceTrackConfiguration,
        projection: TrackProjectionResult
    ) {
        playerCar.transform.translation.y = projection.pose.worldPosition.y
        guard projection.isOutsideTrackBounds else { return }

        let overflow = abs(projection.rawLateralOffset) - track.specification.halfTrackWidth
        let recoveryAlpha = clampedTrackValue(
            overflow / max(track.specification.wallPadding, 0.25),
            min: 0,
            max: 1
        )
        // ... 按 overflow 混合夹回位置、回正 yaw、强制减速 ...
    }
}
```

从功能上说，这里把“参数化赛道”正式提升成了**比赛规则的单一事实来源**：渲染用的是静态 mesh，比赛逻辑用的是共享参数定义，两者不再混在一起。

## 4. `CameraSystem.swift` + `RacingSceneAssembler.swift`：接通正式跟车相机与车轮 objectOverrides

阶段 2 的 camera/assembler 仍然偏骨架：相机只是单纯沿 `trackProjection.forward` 做追尾偏移，scene assembly 虽然已经能输出赛道和车，但玩家车没有 objectOverrides，也就还谈不上把前轮转向与车轮滚动正式送进 renderer。

### 4.1 `CameraSystem.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
// 函数/作用域: struct CameraSystem / update(world:context:)
// 修改前功能: 相机只根据 trackProjection.forward/outward 和 steeringInput 生成基础 follow/look-ahead 偏移。
struct CameraSystem: RacingWorldSystem {
    private let baseFollowDistance: Float = 8.5
    private let baseFollowHeight: Float = 3.4
    private let maxFollowDistanceGain: Float = 2
    private let baseLookAheadDistance: Float = 2.8
    private let maxLookAheadGain: Float = 2.2
    private let steeringLookBias: Float = 1.2

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let speedFactor = clampedCameraValue(
            abs(world.playerCar.forwardSpeedMetersPerSecond) / 20,
            min: 0,
            max: 1
        )
        let followDistance = baseFollowDistance + (speedFactor * maxFollowDistanceGain)
        let lookAheadDistance = baseLookAheadDistance + (speedFactor * maxLookAheadGain)
        let steeringBias = world.playerCar.steeringInput * steeringLookBias

        world.camera.worldFollowOffset =
            scaled(world.trackProjection.forward, by: -followDistance)
            + scaled(world.trackProjection.outward, by: -steeringBias)
            + RenderVector3(x: 0, y: baseFollowHeight, z: 0)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
// 函数/作用域: struct CameraSystem / update(world:context:)
// 修改后功能: 相机开始混合车辆朝向、赛道切线和车道偏移，形成更稳定的 chase camera，而不是只盯着赛道切线。
struct CameraSystem: RacingWorldSystem {
    private let baseFollowDistance: Float = 8.8
    private let baseFollowHeight: Float = 3.6
    private let maxFollowDistanceGain: Float = 2.4
    private let baseLookAheadDistance: Float = 3.2
    private let maxLookAheadGain: Float = 2.6
    private let steeringLookBias: Float = 1.2
    private let laneCenteringBias: Float = 0.8

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let speedFactor = clampedCameraValue(abs(world.playerCar.forwardSpeedMetersPerSecond) / 20, min: 0, max: 1)
        let steeringBias = world.playerCar.steeringInput * steeringLookBias
        let laneBias = clampedCameraValue(
            world.trackProjection.clampedLateralOffset / max(world.track.specification.halfTrackWidth, 0.1),
            min: -1,
            max: 1
        )
        let vehicleForward = cameraForwardVector(
            yawRadians: world.playerCar.transform.rotationEulerRadians.y
        )
        let blendedForward = normalizedCameraVector(
            scaled(vehicleForward, by: 0.65) + scaled(world.trackProjection.forward, by: 0.35),
            fallback: world.trackProjection.forward
        )
        let lateralBias = steeringBias + (laneBias * laneCenteringBias)

        world.camera.worldFollowOffset =
            scaled(blendedForward, by: -(baseFollowDistance + (speedFactor * maxFollowDistanceGain)))
            + scaled(world.trackProjection.outward, by: -lateralBias)
            + RenderVector3(x: 0, y: baseFollowHeight, z: 0)
        // ... 目标点也同步沿 blendedForward / outward 做 look-ahead ...
    }
}
```

### 4.2 `RacingSceneAssembler.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:)
// 修改前功能: 只把赛道和玩家车两个 mesh instance 塞进 snapshot，玩家车没有 objectOverrides。
struct RacingSceneAssembler {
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

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: init(clearColor:playerVehicleAssetID:assetCatalog:) / makeRenderFrameSnapshot(from:) / playerVehicleObjectOverrides(for:)
// 修改后功能: assembler 在初始化时预解析玩家车辆 layout，并在输出 snapshot 时给玩家车注入 wheelSpin/frontWheelSteering 对应的 objectOverrides。
struct RacingSceneAssembler {
    private let playerVehicleAssetID: RenderMeshAssetID
    private let playerVehicleLayout: VehicleMeshLayout?

    init(
        clearColor: RenderClearColor = RenderClearColor(red: 0.07, green: 0.09, blue: 0.12, alpha: 1),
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

    func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
        // ... 继续输出赛道 mesh 和 RenderCamera3D ...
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
                    objectOverrides: playerVehicleObjectOverrides(for: world.playerCar),
                    submeshOverrides: []
                )
            ],
            triangle: nil
        )
    }
}
```

到这一步，阶段 4 计划里要求的 renderer-facing 输出链就已经接通了：赛道 mesh、玩家车 mesh、跟车相机，以及依赖 `objectOverrides` 的前轮转向/车轮滚动。

## 验证结果

- `ReadLints`：本轮修改文件未读到新增 lints。
- `xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build`：通过。
- `xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build`：通过。
- 构建日志里仍然能看到已有的 `CarPreviewEngine.swift` / `TriangleDemoEngine.swift` actor-isolation warning，以及 `AppIntents` metadata warning；本轮阶段 4 新引入的 `VehicleMeshLayout.swift` actor-isolation warning 已在复验前消除。

## 本阶段交付边界回看

- 已完成：街机式单车动力学、参数赛道投影、轻量越界约束、跟车相机、赛道/玩家车 scene assembly、车轮 objectOverrides 正式接线。
- 明确未做：阶段 5 的单向跨越计圈、防抖、5 圈总计时与完赛冻结；阶段 6 的 HUD contract / overlay restart button；阶段 7 的 iOS 装配切换。
- 本轮没有提交；只是把阶段 4 的实际代码改动记录为 markdown。
