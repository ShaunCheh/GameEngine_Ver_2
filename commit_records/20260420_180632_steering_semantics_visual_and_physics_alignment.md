# 20260420_180632_steering_semantics_visual_and_physics_alignment

## 记录范围

- 本文件如实记录本轮围绕“轮胎摆动方向与方向盘不一致”这一问题实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_180632` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild`，以及本轮实际执行过的方向语义验证脚本输出，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Engine/VehicleMeshLayout.swift`
  - `GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift`
  - `GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift`
- 本轮**没有**修改输入系统，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮方向语义修复生成记录前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动全部集中在“轮胎可视摆动 + 车辆物理转向 + 相机转向偏置”这 3 个文件。
 M GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
```

```bash
# 文件路径: 本轮方向语义修复的差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/VehicleMeshLayout.swift" "GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift" "GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift"
# 功能说明: 统计本轮修复在 3 个已跟踪文件上的实际增量规模。
 GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift  |  4 +++-
 .../Engine/Racing/Systems/VehicleDynamicsSystem.swift      |  4 +++-
 GameEngine_Ver_2/Engine/VehicleMeshLayout.swift            | 14 ++++++++++++--
 3 files changed, 18 insertions(+), 4 deletions(-)
```

从当前 changes 看，这一轮不是去调整某个 UI 滑块的取值范围，也不是重新解释虚拟输入，而是把“右打方向”的语义链完整收口到三层：

- 车轮**可视摆动方向**
- 车辆**物理偏航方向**
- 相机**跟车偏置方向**

也就是说，这次修改的目标不是只把某一层看起来修对，而是让“输入语义 -> 轮胎摆动 -> 车辆运动 -> 相机观察”整条链条重新一致。

## 1. `VehicleMeshLayout.swift`：让 `.negativeX` 车辆资产的前轮可视摆动方向自动反号

在修改前，`VehicleMeshForwardAxis` 只表达了整车可视朝向修正：

- `positiveX` 不补偿
- `negativeX` 补一个 `π` 的车身 `yaw`

但它并没有同时表达“当前资产的前轮左右摆动应该用什么符号”。这样会导致：

- 车身朝向修正后看起来正常
- 但前轮 `y` 旋转仍按旧的 `+X` 前向资产理解
- 于是方向盘右移时，前轮可视摆动仍然可能朝反方向

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: VehicleMeshForwardAxis.visualYawCorrectionRadians / wheelTransform(steeringRadians:wheelSpinRadians:)
// 修改前功能: 共享车辆解释层只修正整车朝向，不修正前轮可视转向的正负号。
enum VehicleMeshForwardAxis: Equatable {
    case positiveX
    case negativeX

    var visualYawCorrectionRadians: Float {
        switch self {
        case .positiveX:
            return 0
        case .negativeX:
            return .pi
        }
    }
}

private func wheelTransform(
    steeringRadians: Float,
    wheelSpinRadians: Float
) -> RenderTransform3D {
    return RenderTransform3D(
        translation: .zero,
        rotationEulerRadians: RenderVector3(
            x: 0,
            y: steeringRadians,
            z: wheelSpinRadians
        ),
        rotationOrder: .yThenZThenX,
        scale: .one
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: VehicleMeshForwardAxis.visualSteeringSignMultiplier / wheelTransform(steeringRadians:wheelSpinRadians:)
// 修改后功能: 在共享车辆解释层中显式表达前轮可视转向符号，让 .negativeX 资产自动把前轮左右摆动方向翻正。
enum VehicleMeshForwardAxis: Equatable {
    case positiveX
    case negativeX

    var visualYawCorrectionRadians: Float {
        switch self {
        case .positiveX:
            return 0
        case .negativeX:
            return .pi
        }
    }

    var visualSteeringSignMultiplier: Float {
        switch self {
        case .positiveX:
            return 1
        case .negativeX:
            return -1
        }
    }
}

private func wheelTransform(
    steeringRadians: Float,
    wheelSpinRadians: Float
) -> RenderTransform3D {
    let resolvedSteeringRadians = steeringRadians * forwardAxis.visualSteeringSignMultiplier
    return RenderTransform3D(
        translation: .zero,
        rotationEulerRadians: RenderVector3(
            x: 0,
            y: resolvedSteeringRadians,
            z: wheelSpinRadians
        ),
        rotationOrder: .yThenZThenX,
        scale: .one
    )
}
```

这里的关键变化是：

1. `VehicleMeshForwardAxis` 不再只负责“车身朝哪边朝向”，而是同时负责“前轮可视摆动符号”。
2. 对 `low_poly_car_1` 这种 `.negativeX` 资产，前轮 `y` 旋转会自动乘以 `-1`。
3. 这让“方向盘右移”和“轮胎向右摆动”重新回到同一语义。

换句话说，本轮没有去改前轮角度大小，而是把“前轮角度的正负号属于资产解释层”这件事正式落到了共享车辆布局里。

## 2. `VehicleDynamicsSystem.swift`：修正车辆物理偏航的正负号

在修改前，物理层仍然保留旧的偏航方向定义：

- `steeringInput > 0`
- `frontWheelSteeringRadians > 0`
- `yawRate > 0`
- `nextYaw = currentYaw + yawRate * dt`

但在当前这套世界坐标和跟车视角里，**正 yaw 对应的是屏幕左转**。因此会出现：

- 轮胎可视摆动已经向右
- 车子却还是往左走

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: update(world:context:)
// 修改前功能: 物理偏航沿用旧的正负号约定，正的前轮转角会继续产出屏幕向左的车辆偏航。
let yawRate = tan(world.playerCar.frontWheelSteeringRadians)
    * averagedSpeed
    / steeringWheelbaseMeters
let nextYaw = normalizedAngle(
    world.playerCar.transform.rotationEulerRadians.y + (yawRate * deltaSeconds)
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
// 函数/作用域: update(world:context:)
// 修改后功能: 在当前世界基底下把“steer right”映射为负 yawRate，从而让正的方向输入最终对应屏幕右转。
// In this world basis, positive yaw rotates the car toward screen-left,
// so a positive "steer right" wheel angle must produce a negative yaw.
let yawRate = -tan(world.playerCar.frontWheelSteeringRadians)
    * averagedSpeed
    / steeringWheelbaseMeters
let nextYaw = normalizedAngle(
    world.playerCar.transform.rotationEulerRadians.y + (yawRate * deltaSeconds)
)
```

这一步修掉的是“车辆运动方向”层面的符号问题，而不是前轮可视问题。  
也就是说，本轮之后：

- `steeringInput = +1` 仍然表示“向右”
- 但物理偏航不再把这个正值解释成屏幕左转

因此，车轮摆动和车辆真实运动方向终于被拉回到同一个方向语义里。

## 3. `CameraSystem.swift`：同步修正相机的转向偏置符号

如果只改物理偏航而不改相机偏置，虽然车子的真实转向方向会被翻正，但相机仍会按旧语义去“看向左边”，结果屏幕感知会继续别扭。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
// 函数/作用域: update(world:context:)
// 修改前功能: 跟车相机的 steeringBias 仍按旧符号约定直接使用 steeringInput，和修正后的物理右转语义不一致。
let steeringBias = world.playerCar.steeringInput * steeringLookBias
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
// 函数/作用域: update(world:context:)
// 修改后功能: 相机 look-ahead 偏置符号与物理转向同步翻正，确保“右打方向时相机也朝右侧偏置”。
// Keep camera look-ahead aligned with the player-facing "right is right"
// convention after the vehicle yaw sign is flipped in dynamics.
let steeringBias = -world.playerCar.steeringInput * steeringLookBias
```

这一步的意义是：

- 不改变相机跟车结构
- 只修正相机对“左右转向”的解释符号
- 让相机观察方向继续和车辆真实运动方向保持一致

因此，本轮不是单纯改了物理层，而是把“轮胎摆动方向、车辆运动方向、相机偏置方向”三者的语义一起对齐。

## 4. 本轮没有去改输入层

这轮没有改：

- `VirtualControlsLayout`
- `VirtualControlsSystem`
- `VehicleInputMappingSystem`

原因是排查已经确认：

- 虚拟方向滑块本身的取值定义没有错
- 键盘 / 虚拟输入都把“向右”定义为正值
- 真正出问题的是后面两层：
  - 资产解释层里的前轮可视符号
  - 物理/相机层里的偏航和观察符号

因此本轮修法没有去碰输入层，而是直接修正更靠近根因的“资产解释 + 物理偏航 + 相机偏置”。

## 5. 验证结果

### 5.1 静态检查与编译

```bash
# 文件路径: 本轮方向语义修复的静态验证摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面保留的是本轮真实执行过的关键验证结论，不是示例文本。
ReadLints(
  GameEngine_Ver_2/Engine/VehicleMeshLayout.swift,
  GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift,
  GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
)
=> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮构建日志里仍能看到一些已有 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在本轮修复前已经存在，不是这次方向语义修复新引入的问题。

### 5.2 方向语义验证

本轮额外执行了两个小脚本，分别验证：

1. `.negativeX` 资产的前轮可视转向会自动反号
2. 物理偏航修正后，“向右输入”会对应屏幕右转

验证结果如下：

```bash
# 文件路径: 本轮方向语义修复的可视转向验证
# 函数/命令: python3 验证脚本
# 功能说明: 确认 .negativeX 资产会把前轮可视转向从输入正值映射成负的局部 y 旋转。
input steering= 0.45
visual steering= -0.45
```

```bash
# 文件路径: 本轮方向语义修复的屏幕左右转向验证
# 函数/命令: python3 验证脚本
# 功能说明: 确认修复后的物理偏航语义已经变成“正的 steeringInput 对应屏幕右转”。
steering=-0.50 -> heading=(+0.995,-0.100) -> on-screen turns left
steering=+0.50 -> heading=(+0.995,+0.100) -> on-screen turns right
```

这两条输出分别对应了本轮修复的两部分：

- 第一条验证“轮胎摆动方向和方向盘一致”
- 第二条验证“车辆真实运动方向也和方向盘一致”

## 6. 结论

这次修改的本质不是“再调一次角度”，而是：

> 把“向右打方向”的语义同时拉通到了前轮可视摆动、车辆物理偏航和相机跟车偏置这三层。

更具体地说：

- **已完成**
  - 为 `.negativeX` 车辆资产新增前轮可视转向符号修正
  - 把车辆物理偏航的正负号翻到与玩家感知一致
  - 把相机 `steeringBias` 同步到相同语义
  - 完成 lints、双端编译和两组方向语义验证

- **本轮没有做**
  - 没有修改虚拟方向滑块的取值定义
  - 没有修改 `VehicleInputMappingSystem`
  - 没有改赛道、HUD 或 renderer 数学
  - 没有处理已有 actor-isolation warning
  - 没有提交 commit

到生成本记录前，工作区里与本轮问题直接相关的 changes 仍然只有这 `3` 个代码文件；生成本记录后，本文件会作为新的 `commit_records` 条目额外出现。

## 7. 生成记录后的工作区状态

```bash
# 文件路径: 生成本记录文件后的工作区状态
# 函数/命令: git status --short
# 功能说明: 如实保留新增本记录后，工作区出现的额外未跟踪 markdown 条目。
 M GameEngine_Ver_2/Engine/Racing/Systems/CameraSystem.swift
 M GameEngine_Ver_2/Engine/Racing/Systems/VehicleDynamicsSystem.swift
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
?? commit_records/20260420_180632_steering_semantics_visual_and_physics_alignment.md
```
