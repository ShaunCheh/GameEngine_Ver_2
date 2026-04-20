# 20260420_154233_stage5_lap_counting_finish_freeze

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 5：接通 5 圈规则、总计时和完赛冻结”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_154233` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short`、逐文件 `git diff`、`git diff --stat`、当前源码，以及本轮 `ReadLints` / `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本阶段完成的是：把阶段 4 已经建立的赛道投影缓存真正接成“5圈规则 + 单向跨越计圈 + 总计时冻结 + 完赛冻结”这一条比赛规则链。
- 本阶段**没有**实现阶段 6 的 HUD contract、Overlay restart button，也**没有**切换 `iOSViewController.swift` 到 `RacingGameEngine`；这两部分仍然留在后续阶段。

## 当前改动概览

```bash
# 文件路径: 阶段 5 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与阶段 5 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 5 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift" "GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift" "GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift"
# 功能说明: 下面是阶段 5 三个已跟踪文件的增量统计。
 GameEngine_Ver_2/Engine/Racing/RaceWorld.swift     | 18 +++++
 .../Engine/Racing/Systems/LapTimingSystem.swift    | 93 +++++++++++++++++++++-
 .../Engine/Racing/Systems/RaceFlowSystem.swift     |  1 +
 3 files changed, 111 insertions(+), 1 deletion(-)
```

从当前 changes 看，这一阶段只动了 3 个 engine 侧文件，没有额外改 renderer、platform 或 asset pipeline。也就是说，这一轮是纯规则层收口：在已有赛车 world + systems 主链上把“计圈/计时/完赛冻结”闭环起来。

## 1. `RaceWorld.swift`：把起终点防抖状态收进 `RaceSessionState`

阶段 4 结束时，`RaceSessionState` 只有 `phase / completedLaps / targetLaps / elapsedTime` 这些公开比赛状态。这样虽然足够让 `RaceFlowSystem` 判断“是否 finished”，但还不够支撑一个稳定的“单向跨越 + 防抖”计圈器，因为门线防抖需要记住上一帧门线相位以及是否已经 re-arm。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: RaceSessionState
// 修改前功能: session 只持有阶段 4 所需的基础比赛状态，还没有起终点门线防抖缓存。
struct RaceSessionState: Equatable {
    var phase: RacePhase = .ready
    var completedLaps: Int = 0
    var targetLaps: Int = 5
    var elapsedTime: TimeInterval = 0
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RaceWorld.swift
// 函数/作用域: StartFinishGateState / RaceSessionState
// 修改后功能: session 正式收纳起终点门线防抖状态，并暴露 currentLap 计算属性，供后续计圈和 HUD 直接消费。
/// Internal debounce state for the start/finish gate. Stage 5 keeps it inside
/// the session so lap counting remains deterministic and later restart logic
/// can reset the full race by resetting the world/session state.
struct StartFinishGateState: Equatable {
    var isArmed = false
    var lastSignedDistance: Float? = nil
}

struct RaceSessionState: Equatable {
    var phase: RacePhase = .ready
    var completedLaps: Int = 0
    var targetLaps: Int = 5
    var elapsedTime: TimeInterval = 0
    var startFinishGate = StartFinishGateState()

    var currentLap: Int {
        let clampedTargetLaps = max(targetLaps, 1)
        if phase == .finished {
            return clampedTargetLaps
        }

        return min(max(completedLaps + 1, 1), clampedTargetLaps)
    }
}
```

这一改动的关键点不只是“多了一个状态结构体”，而是明确了**起终点防抖属于比赛 session 状态，而不是 `LapTimingSystem` 的私有缓存**。这样后面做 restart 时，只要重置 `RaceWorld` / `RaceSessionState`，计圈器内部状态也会一起恢复，不会留下隐藏状态。

其中 `currentLap` 这次虽然还没有接 HUD，但已经提前把“当前应该显示第几圈”的规则稳定下来，避免阶段 6 又去重复推导一遍。

## 2. `LapTimingSystem.swift`：从“纯计时器”升级成单向跨越计圈器

阶段 4 结束时，`TrackProjectionSystem` 已经能给出：

- `startFinishSignedDistance`
- `startFinishLateralOffset`
- `startFinishForwardAlignment`

但 `LapTimingSystem` 还只是一个最小占位版：只要 `phase == .running` 就简单累加 `elapsedTime`，完全没有消费这些门线语义，因此也没有 5 圈规则，更没有“起终点附近来回抖动时不重复加圈”的能力。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
// 函数/作用域: LapTimingSystem.update(world:context:)
// 修改前功能: 只在 running 时累加 elapsedTime，不做门线判定、计圈或最后一圈时间冻结。
import Foundation

struct LapTimingSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase == .running else {
            return
        }

        world.session.elapsedTime += max(context.deltaTime, 0)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
// 函数/作用域: LapTimingSystem.update(world:context:) / startFinishGateSample(...) / didCompleteLap(...) / estimatedCrossingAlpha(...)
// 修改后功能: 正式基于参数赛道门线缓存做单向跨越计圈、防抖，以及最后一圈跨线时的精细化计时截断。
import Foundation

struct LapTimingSystem: RacingWorldSystem {
    private let gateRearmDistance: Float = 1.2
    private let gateForwardAlignmentThreshold: Float = 0.55
    private let gateLateralPadding: Float = 0.75

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase == .running else {
            return
        }

        let deltaTime = max(context.deltaTime, 0)
        let targetLaps = max(world.session.targetLaps, 1)
        let gateSample = startFinishGateSample(
            from: world.trackProjection,
            track: world.track
        )

        if gateSample.isValidForLapCounting,
           gateSample.signedDistance <= -gateRearmDistance {
            world.session.startFinishGate.isArmed = true
        }

        let completedLapThisFrame = didCompleteLap(
            session: world.session,
            gateSample: gateSample
        )

        if completedLapThisFrame,
           world.session.completedLaps + 1 >= targetLaps {
            let crossingAlpha = estimatedCrossingAlpha(
                previousSignedDistance: world.session.startFinishGate.lastSignedDistance,
                currentSignedDistance: gateSample.signedDistance
            )
            world.session.elapsedTime += deltaTime * crossingAlpha
        } else {
            world.session.elapsedTime += deltaTime
        }

        if completedLapThisFrame {
            world.session.completedLaps += 1
            world.session.startFinishGate.isArmed = false
        }

        world.session.startFinishGate.lastSignedDistance =
            gateSample.isValidForLapCounting ? gateSample.signedDistance : nil
    }
}
```

### 2.1 门线样本筛选：只在“位置合理 + 朝向正确”时允许计圈

这一步新增了 `StartFinishGateSample` 和 `startFinishGateSample(from:track:)`，把“当前车辆是否处在可计圈门线区域内”的判断显式化。

修改后关键片段：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
// 函数/作用域: startFinishGateSample(from:track:)
// 修改后功能: 把门线横向容差和朝向阈值统一收口成一个 gate sample，供 update 与 didCompleteLap 复用。
private struct StartFinishGateSample {
    var signedDistance: Float
    var isValidForLapCounting: Bool
}

private extension LapTimingSystem {
    func startFinishGateSample(
        from trackProjection: TrackProjectionState,
        track: RaceTrackConfiguration
    ) -> StartFinishGateSample {
        let gateHalfWidth = track.specification.halfTrackWidth + gateLateralPadding
        let isValidForLapCounting =
            abs(trackProjection.startFinishLateralOffset) <= gateHalfWidth
            && trackProjection.startFinishForwardAlignment >= gateForwardAlignmentThreshold

        return StartFinishGateSample(
            signedDistance: trackProjection.startFinishSignedDistance,
            isValidForLapCounting: isValidForLapCounting
        )
    }
}
```

这样做的目的，是防止车辆在门线附近横着穿过去、倒着穿过去、或者根本已经偏离赛道门线却仍然拿到一次加圈。

### 2.2 防抖策略：先 re-arm，再只允许负到正的单向跨越

阶段 5 计划明确要求“避免在起终点附近来回抖动导致多次计圈”。这次采用的策略是：

1. 先要求车辆在门线前侧退到足够远的负向距离，满足 `signedDistance <= -gateRearmDistance`
2. 只有被 re-arm 之后，才允许下一次跨线计圈
3. 真正加圈时，必须满足上一帧在负侧、当前帧在正侧，也就是 `previousSignedDistance < 0 && current >= 0`

修改后关键片段：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
// 函数/作用域: update(world:context:) / didCompleteLap(session:gateSample:)
// 修改后功能: 先通过 re-arm 打开计圈闸门，再只在负侧跨到正侧时加一次圈，避免起终点附近抖动重复计圈。
if gateSample.isValidForLapCounting,
   gateSample.signedDistance <= -gateRearmDistance {
    world.session.startFinishGate.isArmed = true
}

let completedLapThisFrame = didCompleteLap(
    session: world.session,
    gateSample: gateSample
)

if completedLapThisFrame {
    world.session.completedLaps += 1
    world.session.startFinishGate.isArmed = false
}

func didCompleteLap(
    session: RaceSessionState,
    gateSample: StartFinishGateSample
) -> Bool {
    guard gateSample.isValidForLapCounting,
          session.startFinishGate.isArmed,
          let previousSignedDistance = session.startFinishGate.lastSignedDistance else {
        return false
    }

    return previousSignedDistance < 0 && gateSample.signedDistance >= 0
}
```

这里真正解决的是“根因”，不是只做一次 `Bool hasCountedThisFrame` 这种临时挡板。因为如果没有 re-arm 机制，车辆在门线附近来回抖动依然会在多个相邻帧内不断满足“过线”条件。

### 2.3 最后一圈计时冻结：只累加到跨线时刻

阶段 5 计划还要求“总用时在 finished 时冻结”。如果只是先累加整帧 `deltaTime`，再在 `RaceFlowSystem` 里把 phase 切成 `finished`，那么最后一帧的剩余时间也会被算进成绩里，最终时间会比真实跨线时刻略大。

这次在 `LapTimingSystem` 内部额外估算了一个 `crossingAlpha`，用于近似本帧里真正跨过门线的时间比例。这样在“完成最后一圈”的那一帧，只会加上跨线前那一段时间。

修改后关键片段：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift
// 函数/作用域: update(world:context:) / estimatedCrossingAlpha(previousSignedDistance:currentSignedDistance:)
// 修改后功能: 如果这一帧正好完成最后一圈，只保留跨线前的时间比例，避免最终成绩包含跨线后的剩余帧时间。
if completedLapThisFrame,
   world.session.completedLaps + 1 >= targetLaps {
    let crossingAlpha = estimatedCrossingAlpha(
        previousSignedDistance: world.session.startFinishGate.lastSignedDistance,
        currentSignedDistance: gateSample.signedDistance
    )
    world.session.elapsedTime += deltaTime * crossingAlpha
} else {
    world.session.elapsedTime += deltaTime
}

func estimatedCrossingAlpha(
    previousSignedDistance: Float?,
    currentSignedDistance: Float
) -> TimeInterval {
    guard let previousSignedDistance,
          previousSignedDistance < 0,
          currentSignedDistance >= 0 else {
        return 1
    }

    let denominator = currentSignedDistance - previousSignedDistance
    guard abs(denominator) > 0.0001 else {
        return 1
    }

    let alpha = -previousSignedDistance / denominator
    return TimeInterval(Swift.min(Swift.max(alpha, 0), 1))
}
```

这一步的结果是：`elapsedTime` 不需要等到阶段 6 才“看起来像最终成绩”，从阶段 5 开始，它在完赛时就已经是冻结后的最终值。

## 3. `RaceFlowSystem.swift`：把完赛冻结从“输入冻结”补成“车辆状态冻结”

阶段 4 结束时，`RaceFlowSystem` 的 finished 语义只做了三件事：

- 当 `completedLaps >= targetLaps` 时把 `phase` 置为 `finished`
- 把 `steeringInput / throttleInput / brakeInput` 归零
- 把 `showRestartButton` 置为 `true`

但这还不够。因为如果这时车速值仍然保留，后续世界状态对外看起来会是“逻辑上已经结束，但车体速度仍然不为 0”。虽然 `VehicleDynamicsSystem` 在 `finished` 时会直接 return，不再推进车体，但为了把“完赛冻结”表达成一个更完整的 world state，这里还需要把 `forwardSpeedMetersPerSecond` 也一起归零。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift
// 函数/作用域: RaceFlowSystem.update(world:context:)
// 修改前功能: 完赛时只冻结输入轴，不清零车辆速度。
struct RaceFlowSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        // ... 以下省略 completedLaps / targetLaps 约束 ...
        if world.session.completedLaps >= world.session.targetLaps {
            world.session.phase = .finished
        }

        if world.session.phase == .finished {
            world.playerCar.steeringInput = 0
            world.playerCar.throttleInput = 0
            world.playerCar.brakeInput = 0
        }

        world.hud.showRestartButton = world.session.phase == .finished
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift
// 函数/作用域: RaceFlowSystem.update(world:context:)
// 修改后功能: 完赛时除了冻结输入，也把 forwardSpeedMetersPerSecond 清零，让 finished 世界状态本身就是静止的。
struct RaceFlowSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        world.session.targetLaps = max(world.session.targetLaps, 1)
        world.session.completedLaps = min(
            max(world.session.completedLaps, 0),
            world.session.targetLaps
        )

        if world.session.completedLaps >= world.session.targetLaps {
            world.session.phase = .finished
        }

        if world.session.phase == .finished {
            world.playerCar.steeringInput = 0
            world.playerCar.throttleInput = 0
            world.playerCar.brakeInput = 0
            world.playerCar.forwardSpeedMetersPerSecond = 0
        }

        world.hud.showRestartButton = world.session.phase == .finished
    }
}
```

这里虽然只多了一行，但语义上很重要：从阶段 5 开始，`finished` 不再只是“停止继续推进”，而是一个真正冻结的结果态。

## 验证结果

```bash
# 文件路径: 阶段 5 修改后的验证命令与结果摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面是本轮实际执行过的验证命令与结果结论。
ReadLints(paths=[
  "GameEngine_Ver_2/Engine/Racing/RaceWorld.swift",
  "GameEngine_Ver_2/Engine/Racing/Systems/LapTimingSystem.swift",
  "GameEngine_Ver_2/Engine/Racing/Systems/RaceFlowSystem.swift"
])
# 结果: No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 结果: Build succeeded

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 结果: Build succeeded
```

构建日志中仍然可以看到已有的 warning：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `AppIntents` metadata extraction warning

这些 warning 在本阶段之前就已存在，不是这次阶段 5 引入的新问题。

## 本阶段交付边界回看

- 已完成：单向跨越计圈、防抖 re-arm、5 圈完成判定、最后一圈时间冻结、finished 状态下的车辆冻结。
- 明确未做：阶段 6 的 HUD contract、总用时/圈数的正式 overlay 显示、restart button 的输入回传与世界重置。
- 本轮没有提交；只是把阶段 5 的实际代码改动如实记录为 markdown。
