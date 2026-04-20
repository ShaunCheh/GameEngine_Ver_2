# 20260420_183142_stage1_steering_indicator_contract_and_snapshot_assembly

## 记录范围

- 本文件如实记录 `@.cursor/plans/方向弧hud计划_672eb3b6.plan.md` 的“阶段 1：冻结 renderer-facing contract 与数据来源”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_183142` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `2` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
- 本轮**没有**进入布局解析、Metal renderer/shader、iOS overlay 装配阶段，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段1记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动全部集中在方向弧 HUD 阶段1涉及的 2 个代码文件。
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
```

```bash
# 文件路径: 本轮阶段1差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift"
# 功能说明: 统计阶段1在已跟踪文件上的实际增量规模。
 GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift   | 11 +++++++++++
 .../Runtime/Rendering/RenderFrameSnapshot.swift             | 13 +++++++++++++
 2 files changed, 24 insertions(+)
```

从当前 changes 看，这一轮并没有开始画方向弧，也没有开始算 gameplay viewport 下方布局，而是先把“**方向弧 HUD 的 renderer-facing 数据契约**”和“**赛车 world 到 snapshot 的数据装配入口**”正式立住。

也就是说，这次修改解决的是：

- 未来独立 steering overlay renderer 应该从哪里拿数据
- 这个数据应该挂在 `RenderFrameSnapshot` 的哪一层
- 赛车路径应该由谁把 `steeringInput` 组装成正式 snapshot

## 1. `RenderFrameSnapshot.swift`：新增独立 steering indicator contract

在修改前，`RenderFrameSnapshot` 对 2D overlay 的正式 contract 只有 `raceHUD`：

- lap / time / restart 这类赛车 HUD 走 `RenderRaceHUDSnapshot`
- 没有独立的方向弧数据载荷

这会导致后续如果直接加方向弧 renderer，就会面临两个不好的选择：

1. 把方向弧硬塞进现有 `RenderRaceHUDSnapshot`
2. 让 renderer 去回读赛车 world 或输入层

这两种都不符合当前已经建立起来的 `Engine -> RenderFrameSnapshot -> Renderer` 边界。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderRaceHUDSnapshot / RenderFrameSnapshot
// 修改前功能: snapshot 只提供 raceHUD 这一个专用赛车 overlay contract，还没有独立的 steering indicator 载荷。
struct RenderRaceHUDSnapshot: Equatable {
    var currentLap: Int
    var targetLaps: Int
    var elapsedTime: TimeInterval
    var restartButton: RenderRaceHUDRestartButton? = nil
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderSteeringIndicatorSnapshot / RenderFrameSnapshot
// 修改后功能: 新增独立 steering indicator contract，并把它作为 RenderFrameSnapshot 的并列可选字段，而不是并入 raceHUD。
struct RenderRaceHUDSnapshot: Equatable {
    var currentLap: Int
    var targetLaps: Int
    var elapsedTime: TimeInterval
    var restartButton: RenderRaceHUDRestartButton? = nil
}

/// Minimal steering-indicator payload published by the racing engine. Stage 1
/// keeps the contract focused on the normalized player steering intent so the
/// first overlay renderer can visualize left/center/right input without
/// coupling itself to wheel-angle dynamics or platform-specific control widgets.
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

这一步的关键点是：

1. `steeringIndicator` 被定义成和 `raceHUD` **并列** 的独立 contract  
   这保证方向弧 HUD 后续可以单独走自己的 layout / renderer / shader 路径。
2. 第一版 contract 只保留 `steeringInput`  
   说明阶段1刻意只冻结“数据语义”，不提前把布局、样式、frame 等渲染细节塞进 snapshot。
3. 其他 engine 路径不会被强制卷入  
   因为 `steeringIndicator` 是可选字段，preview / triangle demo 可以继续保持 `nil`。

所以，这一改动本质上是在渲染快照层开了一个正式扩展缝，而不是开始做具体绘制实现。

## 2. `RacingSceneAssembler.swift`：把 `world.playerCar.steeringInput` 装配进 snapshot

在修改前，`RacingSceneAssembler.makeRenderFrameSnapshot(from:)` 已经会输出：

- camera
- track mesh instance
- player car mesh instance
- `raceHUD`

但还不会输出任何方向弧相关数据。也就是说，哪怕后面新建了 renderer，它也没有正式来源。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / raceHUDSnapshot(from:)
// 修改前功能: scene assembler 只把赛车世界装配成 3D scene + raceHUD，还没有 steering indicator 的 snapshot 入口。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    // ... 省略前面的 camera / meshInstances 组装 ...
    return RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            // ... 省略 track / player car mesh instances ...
        ],
        raceHUD: raceHUDSnapshot(from: world),
        triangle: nil
    )
}

private func raceHUDSnapshot(from world: RaceWorld) -> RenderRaceHUDSnapshot {
    RenderRaceHUDSnapshot(
        currentLap: world.session.currentLap,
        targetLaps: world.session.targetLaps,
        elapsedTime: world.session.elapsedTime,
        restartButton: world.hud.showRestartButton
            ? RenderRaceHUDRestartButton(
                normalizedSafeAreaFrame: RenderNormalizedRect(
                    x: 0.33,
                    y: 0.30,
                    width: 0.34,
                    height: 0.11
                )
            )
            : nil
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / steeringIndicatorSnapshot(from:) / clampedSteeringInput(_:)
// 修改后功能: 在赛车路径里正式产出 steering indicator snapshot，并把 playerCar.steeringInput 规整成 renderer-facing 的 [-1, 1] 语义。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    // ... 省略前面的 camera / meshInstances 组装 ...
    return RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            // ... 省略 track / player car mesh instances ...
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

这里实际做了两层收口：

1. **装配入口收口**
   - `RacingSceneAssembler` 成为方向弧 HUD 数据的正式发布点
   - 后续 renderer 只需要读 `RenderFrameSnapshot.steeringIndicator`
   - 不需要再回读 `RaceWorld` 或输入系统

2. **数值语义收口**
   - `playerCar.steeringInput` 在进入 snapshot 前先被 clamp 到 `[-1, 1]`
   - 这让后续布局和渲染阶段可以直接用“左端/中点/右端”的归一化语义
   - 避免 renderer 里再掺杂输入防御逻辑

因此，这一轮不是“把 steeringInput 简单传下去”，而是把它提升成了正式、稳定、可渲染的 contract。

## 3. 阶段1明确没有做的事

这次修改**没有**进入下面这些层：

- `SteeringIndicatorLayoutResolver`
- gameplay viewport 到逻辑坐标的布局解析
- `SteeringIndicatorMetalRenderer`
- `SteeringIndicatorMetalPipeline`
- `SteeringIndicator.metal`
- `iOSViewController` 的 overlay 装配

也就是说，本阶段只把“数据契约”和“赛车装配入口”立住，严格停在计划里的阶段1边界，没有把阶段2/3/4偷做进去。

## 4. 验证结果

### 4.1 静态检查

```bash
# 文件路径: 阶段1相关文件的静态检查摘要
# 函数/命令: ReadLints
# 功能说明: 检查本轮实际改动文件是否引入新的 lints。
ReadLints(
  GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift,
  GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
)
=> No linter errors found.
```

### 4.2 编译回归

```bash
# 文件路径: 阶段1的构建验证摘要
# 函数/命令: xcodebuild
# 功能说明: 验证新增 steering contract 与赛车 assembler 接入后，macOS / iOS Debug 目标仍可编译通过。
xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮构建日志里仍能看到一些已有 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在本轮修改前已经存在，不是这次阶段1新增的 contract / assembler 改动引入的问题。

## 5. 结论

这次阶段1的实质不是“开始画方向弧”，而是先把后续方向弧 HUD 的正式数据通路固定下来：

- **已完成**
  - 在 `RenderFrameSnapshot` 中新增独立的 `RenderSteeringIndicatorSnapshot`
  - 在 `RenderFrameSnapshot` 中增加并列字段 `steeringIndicator`
  - 在 `RacingSceneAssembler` 中新增 `steeringIndicatorSnapshot(from:)`
  - 把 `world.playerCar.steeringInput` 经 `[-1, 1]` clamp 后接入 renderer-facing snapshot
  - 完成 lints、macOS build、iOS build 回归

- **本轮没有做**
  - 没有新增布局解析文件
  - 没有新增 Metal renderer / pipeline / shader
  - 没有改 `iOSViewController`
  - 没有修改输入系统
  - 没有提交代码

到生成本记录前，工作区里与本轮阶段1直接相关的 changes 仍然只有这 `2` 个代码文件；生成本记录后，本文件会作为新的 `commit_records` 条目额外出现。

## 6. 生成记录后的工作区状态

```bash
# 文件路径: 生成本记录文件后的工作区状态
# 函数/命令: git status --short
# 功能说明: 如实保留新增本记录后，工作区出现的额外未跟踪 markdown 条目。
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
?? commit_records/20260420_183142_stage1_steering_indicator_contract_and_snapshot_assembly.md
```
