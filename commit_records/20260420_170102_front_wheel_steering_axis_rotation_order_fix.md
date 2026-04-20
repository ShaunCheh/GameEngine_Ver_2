# 20260420_170102_front_wheel_steering_axis_rotation_order_fix

## 记录范围

- 本文件如实记录本轮“前轮打方向时，左右前轮的转向轴看起来不再垂直于地面”修复后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_170102` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild`，以及本轮实际执行过的矩阵验证脚本输出，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift`
  - `GameEngine_Ver_2/Engine/VehicleMeshLayout.swift`
- 本轮**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮转向轴修复生成记录前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动全部集中在旋转顺序修复相关的 3 个代码文件。
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
```

```bash
# 文件路径: 本轮转向轴修复的差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift" "GameEngine_Ver_2/Engine/VehicleMeshLayout.swift"
# 功能说明: 统计本轮修复在 3 个已跟踪文件上的实际增量规模。
 GameEngine_Ver_2/Engine/VehicleMeshLayout.swift         |  1 +
 .../Runtime/Rendering/Metal/MeshPipeline.swift          | 17 ++++++++++++++---
 .../Runtime/Rendering/RenderFrameSnapshot.swift         |  6 ++++++
 3 files changed, 21 insertions(+), 3 deletions(-)
```

从当前 changes 看，这一轮不是再去修改前轮角度数值，也不是调相机，而是把问题收口到“**物体局部旋转组合顺序**”这一层：

- 先在渲染契约里为 `RenderTransform3D` 增加可选旋转顺序
- 再在 `MeshPipeline` 中按顺序拼装旋转矩阵
- 最后只让 wheel override 显式选择新的旋转顺序

也就是说，这次修复的目标不是“看起来像对了”，而是从根因上修正“前轮滚动与转向共存时，转向轴被滚动带歪”的问题。

## 1. `RenderFrameSnapshot.swift`：为 3D transform 补充显式旋转顺序契约

修改前，`RenderTransform3D` 只有：

- `translation`
- `rotationEulerRadians`
- `scale`

它并不能表达“这组欧拉角应该按什么顺序组合”，所以 renderer 只能对所有场景物体硬编码一套固定顺序。这对于普通 mesh 实例够用，但对“前轮转向 + 前轮滚动”这种需要**区分旋转层级语义**的 object override 来说不够。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderTransform3D
// 修改前功能: transform 只表达平移、欧拉角和缩放，无法为 wheel override 指定独立的旋转组合顺序。
struct RenderTransform3D: Equatable {
    var translation: RenderVector3 = .zero
    var rotationEulerRadians: RenderVector3 = .zero
    var scale: RenderVector3 = .one

    static let identity = RenderTransform3D()
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderTransformRotationOrder3D / RenderTransform3D
// 修改后功能: 为 renderer-facing transform contract 新增显式旋转顺序，使特定 object override 可以表达“先转向还是先滚动”。
enum RenderTransformRotationOrder3D: Equatable {
    case zThenYThenX
    case yThenZThenX
}

struct RenderTransform3D: Equatable {
    var translation: RenderVector3 = .zero
    var rotationEulerRadians: RenderVector3 = .zero
    var rotationOrder: RenderTransformRotationOrder3D = .zThenYThenX
    var scale: RenderVector3 = .one

    static let identity = RenderTransform3D()
}
```

这里的关键点是：

1. **默认顺序仍保持旧行为**
   - `rotationOrder` 默认值仍然是 `.zThenYThenX`
   - 这保证了原有绝大多数 transform 的行为不变
2. **前轮 override 获得了独立选择权**
   - 只有真正需要特殊旋转语义的 wheel object override，才需要显式切换顺序

因此，这一步不是大范围改 renderer 语义，而是在现有契约上补一个必要的可选扩展点。

## 2. `MeshPipeline.swift`：从硬编码固定旋转顺序改成按 `rotationOrder` 分派

修改前，`MeshPipeline.modelMatrix(for:)` 把所有 3D transform 都固定拼成：

- `translation`
- `rotationZ`
- `rotationY`
- `rotationX`
- `scale`

也就是说，所有对象都强制使用同一套欧拉组合顺序，没有例外。对于前轮来说，这会把“滚动”和“转向”混成一套固定语义，导致 wheel axle 被滚动带出垂直平面。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: modelMatrix(for:)
// 修改前功能: 所有 transform 都被固定按 Z -> Y -> X 的顺序组合旋转矩阵。
private func modelMatrix(for transform: RenderTransform3D) -> simd_float4x4 {
    translationMatrix(for: transform.translation)
        * rotationZMatrix(radians: transform.rotationEulerRadians.z)
        * rotationYMatrix(radians: transform.rotationEulerRadians.y)
        * rotationXMatrix(radians: transform.rotationEulerRadians.x)
        * scaleMatrix(for: transform.scale)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: modelMatrix(for:) / rotationMatrix(for:)
// 修改后功能: modelMatrix 改为按 RenderTransform3D.rotationOrder 生成旋转矩阵，默认保留旧顺序，仅允许特定对象显式选择新顺序。
private func modelMatrix(for transform: RenderTransform3D) -> simd_float4x4 {
    translationMatrix(for: transform.translation)
        * rotationMatrix(for: transform)
        * scaleMatrix(for: transform.scale)
}

private func rotationMatrix(for transform: RenderTransform3D) -> simd_float4x4 {
    switch transform.rotationOrder {
    case .zThenYThenX:
        return rotationZMatrix(radians: transform.rotationEulerRadians.z)
            * rotationYMatrix(radians: transform.rotationEulerRadians.y)
            * rotationXMatrix(radians: transform.rotationEulerRadians.x)
    case .yThenZThenX:
        return rotationYMatrix(radians: transform.rotationEulerRadians.y)
            * rotationZMatrix(radians: transform.rotationEulerRadians.z)
            * rotationXMatrix(radians: transform.rotationEulerRadians.x)
    }
}
```

这一步的实际作用是：

- **不改变默认行为**
  - 所有未显式指定顺序的 transform，仍然走旧的 `.zThenYThenX`
- **允许 wheel override 使用新顺序**
  - 前轮可以改成 `.yThenZThenX`
  - 从而表达“先按轮子局部轴滚动，再整体转向”的组合语义

因此，本轮不是粗暴重写所有 renderer 数学，而是把“可变顺序”限制在需要它的地方。

## 3. `VehicleMeshLayout.swift`：只让车轮 override 显式切到 `yThenZThenX`

修改前，wheel override 只给出了：

- `y = steeringRadians`
- `z = wheelSpinRadians`

但由于 renderer 全局固定用 `Z -> Y -> X`，这组角度最终等价于：

- 先转向
- 再绕父级 `Z` 轴滚动

结果就是前轮的转向轴会随着滚动一起偏离垂直地面方向。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: wheelTransform(steeringRadians:wheelSpinRadians:)
// 修改前功能: wheel override 只能依赖 renderer 的默认旋转顺序，无法表达“转向包裹滚动”的局部组合语义。
private func wheelTransform(
    steeringRadians: Float,
    wheelSpinRadians: Float
) -> RenderTransform3D {
    RenderTransform3D(
        translation: .zero,
        rotationEulerRadians: RenderVector3(
            x: 0,
            y: steeringRadians,
            z: wheelSpinRadians
        ),
        scale: .one
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: wheelTransform(steeringRadians:wheelSpinRadians:)
// 修改后功能: 车轮 object override 显式声明 yThenZThenX 顺序，使滚动发生在已转向的轮子局部坐标系里，而不是继续绕父级 Z 轴打转。
private func wheelTransform(
    steeringRadians: Float,
    wheelSpinRadians: Float
) -> RenderTransform3D {
    RenderTransform3D(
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

这一步是本轮修复真正落地到业务语义的地方：

- `steeringRadians` 仍然是 `Y`
- `wheelSpinRadians` 仍然是 `Z`
- 但 wheel override 不再让 renderer 用默认的 `Z -> Y -> X`
- 而是显式指定为 `Y -> Z -> X`

换句话说，本轮没有去改 wheel angle 本身，而是改了**这两个角是按什么层级关系组合起来的**。

## 4. 本轮为什么不去全局改所有 object 的旋转顺序

如果直接把 `MeshPipeline` 的默认顺序全改成 `Y -> Z -> X`，虽然前轮可能看起来会对，但这会影响：

- 车身
- 赛道
- 其他未来的 mesh instance / object override

这显然不符合“根因修复但不扩大破坏面”的原则。

因此本轮最终采取的是：

1. 渲染契约新增**可选**旋转顺序
2. renderer 根据契约选择顺序
3. 只有前轮 wheel override 显式切到新顺序
4. 默认顺序保持原样

这让修复范围精确收敛到真正出问题的“前轮 object override”。

## 5. 验证结果

### 5.1 静态检查与编译

```bash
# 文件路径: 本轮转向轴修复的静态验证摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面保留的是本轮真实执行过的关键验证结论，不是示例文本。
ReadLints(
  GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift,
  GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift,
  GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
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

这些 warning 在本轮修复前已经存在，不是这次转向轴修复新引入的问题。

### 5.2 矩阵语义验证

本轮还额外执行了一个小脚本，对同一组 `steer = 0.45`、`spin = 1.10` 做“旧顺序”和“新顺序”的轴向计算。验证结果如下：

```bash
# 文件路径: 本轮转向轴修复的矩阵语义验证
# 函数/命令: python3 验证脚本
# 功能说明: old 表示旧的 Z -> Y 组合顺序；new 表示修复后的 Y -> Z 组合顺序。目标是确认新顺序下车轮轴向不会再出现 y 分量。
old axle= (0.197299, 0.387644, 0.900447)
new axle= (0.434966, 0.0, 0.900447)
```

这里最关键的是：

- **旧顺序**下，轴向出现了 `y = 0.387644`
  - 说明轮轴被带出了水平面
- **新顺序**下，轴向变成 `y = 0.0`
  - 说明滚动不再让转向轴偏离垂直地面语义

这和本轮排查时观察到的现象是完全对上的，也说明修复落在了真正的根因层。

## 6. 结论

这次修改的本质不是“调一下前轮角度”，而是：

> 为 `RenderTransform3D` 正式补上了可选旋转组合顺序，并让前轮 wheel override 从默认顺序切到更符合车辆语义的局部组合方式。

更具体地说：

- **已完成**
  - 为 `RenderTransform3D` 新增 `RenderTransformRotationOrder3D`
  - 为 `MeshPipeline` 增加按 `rotationOrder` 生成旋转矩阵的逻辑
  - 只让 `wheelTransform(...)` 显式切到 `.yThenZThenX`
  - 完成 lints、双端编译和矩阵语义验证

- **本轮没有做**
  - 没有修改前轮转角数值
  - 没有修改 `VehicleDynamicsSystem` 的输入或物理逻辑
  - 没有改相机、赛道或 HUD
  - 没有处理已有 actor-isolation warning
  - 没有提交 commit

到生成本记录后，工作区的真实状态如下：

```bash
# 文件路径: 本轮转向轴修复记录生成后的工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录后的真实 changes；3 个代码文件仍保持未提交，本记录文件作为新的 commit_records 条目出现。
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
?? commit_records/20260420_170102_front_wheel_steering_axis_rotation_order_fix.md
```
