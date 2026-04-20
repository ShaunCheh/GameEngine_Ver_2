# 20260420_213506_stage1_shared_vehicle_arc_kinematics_and_predictor

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 1：抽共享运动学内核，避免真实车辆行为与预测线漂移”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_213506` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift`
  - `GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleArcKinematics.swift`
  - `GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleTrajectoryPredictor.swift`
- 本轮**没有**修改任何已有 `.md` 文件，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段1记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动包含 1 个已跟踪文件修改和 2 个新的轨迹预测核心文件。
 M GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
?? GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleArcKinematics.swift
?? GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleTrajectoryPredictor.swift
```

```bash
# 文件路径: 本轮阶段1已跟踪文件差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift" "GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleArcKinematics.swift" "GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleTrajectoryPredictor.swift"
# 功能说明: 统计已跟踪源码的真实增量规模；注意新建且未跟踪的两个轨迹预测文件不会出现在这份 diff stat 中。
 .../Racing/Systems/VehicleDynamicsSystem.swift     | 37 +++++-----------------
 1 file changed, 8 insertions(+), 29 deletions(-)
```

从当前 changes 看，这一轮不是把预测结果写回 world，也不是开始绘制地面轨迹，而是先把“真实车辆推进”和“未来轨迹采样”共用的运动学内核正式收口：

- 把 `yawRate`、`forwardVector`、`constant-speed pose advance` 抽成共享 helper
- 让 `VehicleDynamicsSystem` 改为直接复用这套 helper
- 新增 `VehicleTrajectoryPredictor`，先冻结“当前速度常量 + 当前前轮角常量”的默认预测语义

也就是说，这次修改解决的是：

- 真实车辆和未来预测不再各写一套转向公式
- 未来如果继续调整转向符号、wheelbase 或前向积分方式，真实车和预测线会自动跟着一致
- 阶段2/3后续接 world / render contract 时，可以直接复用阶段1已经冻结的预测输入输出模型

而本轮**刻意不做**的是：

- 不新增 `TrajectoryPredictionSystem`
- 不修改 `RaceWorld`
- 不修改 `RenderFrameSnapshot`
- 不修改任何 Metal pipeline 或 shader

## 1. `VehicleArcKinematics.swift`：新增共享常量转向运动学内核

在修改前，赛车路径里的常量转向运动学逻辑完全散落在 `VehicleDynamicsSystem.swift` 的私有实现里。后续如果预测器要直接画未来轨迹，只能再复制一份 `yawRate`、`forwardVector` 和位姿推进公式。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleArcKinematics.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，常量转向运动学还没有独立的共享 helper。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleArcKinematics.swift
// 函数/作用域: VehicleArcAdvanceResult / VehicleArcKinematics.yawRate(...) / forwardVector(...) / advancePoseConstantSpeed(...)
// 修改后功能: 新增真实车辆推进与未来轨迹预测共用的常量转向运动学内核，统一 wheelbase、转向符号、前向向量与位姿前进语义。
struct VehicleArcAdvanceResult: Equatable {
    var transform: RenderTransform3D
    var traveledDistanceMeters: Float
    var yawRateRadiansPerSecond: Float
}

struct VehicleArcKinematics: Equatable {
    var wheelbaseMeters: Float

    static let racingDefault = VehicleArcKinematics(wheelbaseMeters: 2.55)

    func yawRate(
        speedMetersPerSecond: Float,
        steeringRadians: Float
    ) -> Float {
        guard abs(wheelbaseMeters) > 0.0001 else {
            return 0
        }

        return -tan(steeringRadians) * speedMetersPerSecond / wheelbaseMeters
    }

    func forwardVector(yawRadians: Float) -> RenderVector3 {
        RenderVector3(
            x: cos(yawRadians),
            y: 0,
            z: -sin(yawRadians)
        )
    }

    func advancePoseConstantSpeed(
        from transform: RenderTransform3D,
        speedMetersPerSecond: Float,
        steeringRadians: Float,
        deltaTime: Float
    ) -> VehicleArcAdvanceResult {
        let safeDeltaTime = max(deltaTime, 0)
        let resolvedYawRate = yawRate(
            speedMetersPerSecond: speedMetersPerSecond,
            steeringRadians: steeringRadians
        )
        let nextYaw = normalizedAngle(
            transform.rotationEulerRadians.y + (resolvedYawRate * safeDeltaTime)
        )
        let traveledDistanceMeters = speedMetersPerSecond * safeDeltaTime
        // ... 继续统一 yaw 包裹、前向平移和返回结果 ...
    }
}
```

这一部分落下来的关键点是：

1. `yawRate` 的符号语义被正式收口，不再只存在于 `VehicleDynamicsSystem` 的局部代码里。
2. `forwardVector` 与 `advancePoseConstantSpeed(...)` 形成完整的位姿推进单元，后续 predictor 可直接复用。
3. `racingDefault` 把第一版 wheelbase 固定为 `2.55`，真实车辆和未来预测共用同一份默认值。

## 2. `VehicleDynamicsSystem.swift`：真实车辆推进改为复用共享运动学 helper

在修改前，`VehicleDynamicsSystem` 内部自己持有 `steeringWheelbaseMeters`，并且在本文件里直接计算：

- `yawRate`
- `nextYaw`
- `forwardVector`
- 平移推进

这些公式如果后续再在 predictor 里重复一份，非常容易造成真实车和预测线语义漂移。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: update(world:context:) / private forwardVector(...) / private scaled(...)
// 修改前功能: 车辆动力学系统在本文件内部直接持有 wheelbase、yawRate 与前向积分实现，未来预测器若要复用，只能再复制一套逻辑。
private let steeringWheelbaseMeters: Float = 2.55

let averagedSpeed = (currentSpeed + nextSpeed) * 0.5
// In this world basis, positive yaw rotates the car toward screen-left,
// so a positive "steer right" wheel angle must produce a negative yaw.
let yawRate = -tan(world.playerCar.frontWheelSteeringRadians)
    * averagedSpeed
    / steeringWheelbaseMeters
let nextYaw = normalizedAngle(
    world.playerCar.transform.rotationEulerRadians.y + (yawRate * deltaSeconds)
)
let traveledDistance = averagedSpeed * deltaSeconds

world.playerCar.forwardSpeedMetersPerSecond = nextSpeed
world.playerCar.transform.rotationEulerRadians.y = nextYaw
world.playerCar.transform.translation = world.playerCar.transform.translation
    + scaled(forwardVector(yawRadians: nextYaw), by: traveledDistance)
world.playerCar.wheelSpinRadians = normalizedAngle(
    world.playerCar.wheelSpinRadians + (traveledDistance * wheelSpinRadiansPerMeter)
)

private func forwardVector(yawRadians: Float) -> RenderVector3 { /* ... */ }
private func scaled(_ vector: RenderVector3, by scalar: Float) -> RenderVector3 { /* ... */ }
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: update(world:context:)
// 修改后功能: 真实车辆推进改为直接复用 VehicleArcKinematics，让真实车和未来预测共用一套常量转向位姿推进语义。
private let arcKinematics: VehicleArcKinematics = .racingDefault

let averagedSpeed = (currentSpeed + nextSpeed) * 0.5
let motionStep = arcKinematics.advancePoseConstantSpeed(
    from: world.playerCar.transform,
    speedMetersPerSecond: averagedSpeed,
    steeringRadians: world.playerCar.frontWheelSteeringRadians,
    deltaTime: deltaSeconds
)

world.playerCar.forwardSpeedMetersPerSecond = nextSpeed
world.playerCar.transform = motionStep.transform
world.playerCar.wheelSpinRadians = normalizedAngle(
    world.playerCar.wheelSpinRadians + (motionStep.traveledDistanceMeters * wheelSpinRadiansPerMeter)
)
```

这里真实发生的变化是：

1. `VehicleDynamicsSystem` 仍然自己负责油门、刹车、阻力和速度更新。
2. 但真正的“给定速度 + 给定前轮角后如何前进”已经下沉到共享 helper。
3. 原本文件内私有的 `forwardVector(...)` 和 `scaled(...)` 已被删除，不再保留第二套局部积分逻辑。

这一步是本轮阶段1的核心：不是改手感，而是把手感背后的几何推进语义收口成共享实现。

## 3. `VehicleTrajectoryPredictor.swift`：冻结阶段1的默认预测输入输出模型

在修改前，项目里还没有任何专门用于“未来短距离轨迹预测”的 request / sample / predictor 类型。也就是说，阶段2如果想往 `RaceWorld` 写预测结果，还没有稳定的纯计算模型可用。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleTrajectoryPredictor.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，阶段1尚未建立轨迹预测的最小 request / sample / predictor 模型。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/TrajectoryPrediction/VehicleTrajectoryPredictor.swift
// 函数/作用域: VehicleTrajectoryPredictionRequest / VehicleTrajectoryPredictionSample / VehicleTrajectoryPredictor.predict(...)
// 修改后功能: 新增第一版 predictor，冻结“当前速度常量 + 当前前轮角常量 + fixedTime / fixedDistance 离散采样”的默认预测语义。
struct VehicleTrajectoryPredictionRequest: Equatable {
    var transform: RenderTransform3D
    var speedMetersPerSecond: Float
    var steeringRadians: Float
    var rangeMode: TrajectoryPredictionRangeMode = .fixedTime(seconds: 0.8)
    var sampleCount: Int = 20
}

struct VehicleTrajectoryPredictionSample: Equatable {
    var transform: RenderTransform3D
    var elapsedTimeSeconds: Float
    var distanceMeters: Float
}

struct VehicleTrajectoryPredictor {
    var kinematics: VehicleArcKinematics = .racingDefault

    func predict(
        request: VehicleTrajectoryPredictionRequest
    ) -> [VehicleTrajectoryPredictionSample] {
        let resolvedSampleCount = max(request.sampleCount, 0)
        guard resolvedSampleCount > 0,
              let totalPredictionDuration = totalPredictionDuration(for: request),
              totalPredictionDuration > 0 else {
            return []
        }

        let sampleDeltaTime = totalPredictionDuration / Float(resolvedSampleCount)
        // ... 继续复用 kinematics.advancePoseConstantSpeed(...) 逐步积累时间和距离样本 ...
    }
}
```

这一部分冻结下来的语义是：

1. 第一版 predictor 不关心 throttle / brake 的未来变化，只冻结当前速度和当前前轮角。
2. 第一版同时支持 `fixedTime` 与 `fixedDistance`，但都通过同一套离散采样逻辑产生样本。
3. predictor 的位姿推进并不是新写一套公式，而是直接复用 `VehicleArcKinematics`。

## 4. 为什么阶段1只做共享运动学和 predictor，不接 world / render

这次虽然已经有了 `VehicleTrajectoryPredictor`，但它还没有：

- 写进 `RaceWorld`
- 接进 `RacingGameEngine` 的 system 链
- 装配进 `RenderFrameSnapshot`
- 接到 `SceneMetalRenderer`

这是阶段1刻意保持的边界：

1. 先从根因解决“真实车和预测线可能漂移”的问题。
2. 再在阶段2把预测结果写回 world。
3. 再在阶段3以后把 world 侧结果翻译成 render contract 和 scene 绘制。

这样拆分后，本轮只验证“语义共用是否成立”，不会把 world/render 两层问题混进来。

## 5. 验证结果

`ReadLints` 对本轮新增/修改文件未报告新增问题。

```bash
# 文件路径: 本轮阶段1的 iOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 验证共享运动学 helper、predictor 和重构后的 VehicleDynamicsSystem 都已被 iOS 目标正确编入并通过编译。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 本轮阶段1的 macOS 构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 验证阶段1重构没有破坏 macOS 目标的编译通过性。
** BUILD SUCCEEDED **
```

需要如实说明的是：

- 构建输出里能看到 `VehicleDynamicsSystem.swift`、`VehicleArcKinematics.swift` 和 `VehicleTrajectoryPredictor.swift` 都被 Swift 编译；
- 当前构建里仍有既有 warning，主要落在 `CarPreviewEngine.swift`、`TriangleDemoEngine.swift` 和 AppIntents metadata；
- 这些 warning 不是本轮阶段1新增问题，本轮没有引入新的 lints 或编译错误。

## 6. 本轮结论

阶段1本质上完成的是：**把真实车辆推进和未来轨迹预测统一到同一套常量转向运动学语义**。

这一轮结束后，项目已经具备：

- 一份正式的共享运动学 helper：`VehicleArcKinematics`
- 一个最小可用的预测 request / sample / predictor 模型
- `VehicleDynamicsSystem` 对共享运动学的正式复用

而当前仍然**没有**发生的事情是：

- `TrajectoryPredictionSystem` 还没进入 system 链
- `RaceWorld` 还没保存预测样本
- `RenderFrameSnapshot` 里还没有 `predictedTrajectory`
- scene renderer 还没有开始绘制地面轨迹

也就是说，这一轮是先把“真实车怎么走”和“预测线应该怎么弯”的数学语义钉死，后续阶段才会把这些样本接进 world 和渲染链。
