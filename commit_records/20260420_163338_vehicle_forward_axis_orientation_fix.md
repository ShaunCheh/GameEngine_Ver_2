# 20260420_163338_vehicle_forward_axis_orientation_fix

## 记录范围

- 本文件如实记录本轮“车辆车头/车尾显示反了”修复后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_163338` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild` 与 `iOS Simulator` 运行回归，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Engine/VehicleMeshLayout.swift`
  - `GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift`
  - `GameEngine_Ver_2/Engine/CarPreviewEngine.swift`
- 本轮**没有**修改 `.md` 之外的其他记录文件，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮朝向修复生成记录前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动全部集中在车辆朝向修复相关的 3 个代码文件。
 M GameEngine_Ver_2/Engine/CarPreviewEngine.swift
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
```

```bash
# 文件路径: 本轮朝向修复的差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/VehicleMeshLayout.swift" "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift" "GameEngine_Ver_2/Engine/CarPreviewEngine.swift"
# 功能说明: 统计本轮修复在 3 个已跟踪文件上的实际增量规模。
 GameEngine_Ver_2/Engine/CarPreviewEngine.swift     | 11 +++-
 .../Engine/Racing/RacingSceneAssembler.swift       | 28 +++++++---
 GameEngine_Ver_2/Engine/VehicleMeshLayout.swift    | 62 +++++++++++++++++++---
 3 files changed, 85 insertions(+), 16 deletions(-)
```

从当前 changes 看，这一轮不是在某一个调用点临时给车身加一个 `180°` 旋转，而是把“车模本地前向轴”收口进共享车辆解释层，然后同时同步到：

- 赛车路径的 `RacingSceneAssembler`
- 预览路径的 `CarPreviewEngine`

也就是说，这次修改的目标不是“局部把图摆正”，而是从根因上修复“同一辆车资产的本地前向与引擎默认前向不一致”这个问题。

## 1. `VehicleMeshLayout.swift`：把车模本地前向轴收口到共享车辆解释层

在修改前，`VehicleMeshLayout` 只知道两件事：

- 哪些 object 是前轮
- 哪些 object 是后轮

但它并不知道这辆车资产的**本地前向轴**是什么。因此：

- 轮子前后分组只能用 `x` 较大的那一侧默认当“车头”
- 车身整体朝向不能从共享层统一修正
- 一旦资产本地前向其实是 `-X`，前后轮分组和车身可视朝向就会一起反掉

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: VehicleMeshLayout.resolve(for:using:) / inferred(from:) / fallback(for:)
// 修改前功能: 只推导前后轮 objectID，不表达车辆 mesh 的本地前向轴，也没有统一的整车朝向修正入口。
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

        let frontWheelObjectIDs = Array(wheelObjects.prefix(frontWheelCount).map(\.id))
        let rearWheelObjectIDs = Array(wheelObjects.dropFirst(frontWheelCount).map(\.id))

        return VehicleMeshLayout(
            frontWheelObjectIDs: frontWheelObjectIDs,
            rearWheelObjectIDs: rearWheelObjectIDs
        )
    }

    static func fallback(for assetID: RenderMeshAssetID) -> VehicleMeshLayout? {
        guard assetID == .lowPolyCar1 else {
            return nil
        }

        return VehicleMeshLayout(
            frontWheelObjectIDs: ["whell_002", "whell_001"],
            rearWheelObjectIDs: ["whell_003", "whell"]
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
// 函数/作用域: VehicleMeshForwardAxis / VehicleMeshLayout.resolve(for:using:) / inferred(from:forwardAxis:) / orientedTransform(from:) / forwardAxis(for:)
// 修改后功能: 在共享车辆解释层中显式表达 mesh 本地前向轴，并统一产出整车 yaw 修正与前后轮分组规则。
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

    func sortsFrontAhead(of lhsCenterX: Float, relativeTo rhsCenterX: Float) -> Bool {
        switch self {
        case .positiveX:
            return lhsCenterX > rhsCenterX
        case .negativeX:
            return lhsCenterX < rhsCenterX
        }
    }
}

struct VehicleMeshLayout: Equatable {
    var frontWheelObjectIDs: [String]
    var rearWheelObjectIDs: [String]
    var forwardAxis: VehicleMeshForwardAxis

    static func resolve(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> VehicleMeshLayout? {
        let forwardAxis = Self.forwardAxis(for: assetID)
        if let assetCatalog,
           let asset = try? assetCatalog.loadAsset(id: assetID.rawValue),
           let inferredLayout = inferred(from: asset, forwardAxis: forwardAxis) {
            return inferredLayout
        }

        return fallback(for: assetID)
    }

    static func inferred(
        from asset: MeshRuntimeAsset,
        forwardAxis: VehicleMeshForwardAxis = .positiveX
    ) -> VehicleMeshLayout? {
        let wheelObjects = asset.objects
            .filter { object in
                let normalizedName = "\(object.id) \(object.displayName)".lowercased()
                return normalizedName.contains("wheel") || normalizedName.contains("whell")
            }
            .sorted(by: { lhs, rhs in
                let lhsCenterX = (lhs.bounds.min.x + lhs.bounds.max.x) * 0.5
                let rhsCenterX = (rhs.bounds.min.x + rhs.bounds.max.x) * 0.5
                return forwardAxis.sortsFrontAhead(of: lhsCenterX, relativeTo: rhsCenterX)
            })

        return VehicleMeshLayout(
            frontWheelObjectIDs: frontWheelObjectIDs,
            rearWheelObjectIDs: rearWheelObjectIDs,
            forwardAxis: forwardAxis
        )
    }

    static func fallback(for assetID: RenderMeshAssetID) -> VehicleMeshLayout? {
        guard assetID == .lowPolyCar1 else {
            return nil
        }

        return VehicleMeshLayout(
            frontWheelObjectIDs: ["whell_003", "whell"],
            rearWheelObjectIDs: ["whell_002", "whell_001"],
            forwardAxis: .negativeX
        )
    }

    func orientedTransform(from baseTransform: RenderTransform3D) -> RenderTransform3D {
        let yawCorrection = forwardAxis.visualYawCorrectionRadians
        guard yawCorrection != 0 else {
            return baseTransform
        }

        var adjustedTransform = baseTransform
        adjustedTransform.rotationEulerRadians.y += yawCorrection
        return adjustedTransform
    }
}
```

这里的核心变化有三点：

1. **新增 `VehicleMeshForwardAxis`**
   - 共享层终于知道一辆车 mesh 的本地前向是 `+X` 还是 `-X`
2. **`low_poly_car_1` 被显式标记为 `.negativeX`**
   - 因此整车可视朝向需要补一个 `π` 的 `yaw` 修正
3. **前后轮 fallback 分组被一并修正**
   - 从原来的 `["whell_002", "whell_001"]` 作为前轮
   - 改成 `["whell_003", "whell"]` 作为前轮

这意味着车身朝向和前后轮分组现在由同一个共享解释层控制，不会再出现“车身方向修正了，但轮子前后仍然是反的”这种二次错位。

## 2. `RacingSceneAssembler.swift`：赛车路径不再直接透传 `playerCar.transform`

在修改前，赛车路径组装 mesh 实例时，直接把 `world.playerCar.transform` 发给 renderer。这样做默认假设“引擎的车辆朝向”和“车模资产的本地前向”一致，一旦资产本地前向相反，场景里就会出现：

- 跟车相机其实在车后方
- 但屏幕里看到的却是车头

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / playerVehicleObjectOverrides(for:)
// 修改前功能: 赛车路径直接透传 playerCar.transform，没有车辆 mesh 本地前向修正层。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    let carPosition = world.playerCar.transform.translation

    return RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            RenderMeshInstance(
                assetID: world.playerCar.assetID,
                transform: world.playerCar.transform,
                objectOverrides: playerVehicleObjectOverrides(for: world.playerCar),
                submeshOverrides: []
            )
        ],
        raceHUD: raceHUDSnapshot(from: world),
        triangle: nil
    )
}

private func playerVehicleObjectOverrides(for playerCar: PlayerCarState) -> [RenderMeshObjectOverride] {
    let layout: VehicleMeshLayout?
    if playerCar.assetID == playerVehicleAssetID {
        layout = playerVehicleLayout
    } else {
        layout = VehicleMeshLayout.fallback(for: playerCar.assetID)
    }

    return layout?.objectOverrides(
        wheelSpinRadians: playerCar.wheelSpinRadians,
        frontWheelSteeringRadians: playerCar.frontWheelSteeringRadians
    ) ?? []
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / resolvedPlayerVehicleLayout(for:) / playerVehicleTransform(for:layout:) / playerVehicleObjectOverrides(for:layout:)
// 修改后功能: 赛车路径先解析共享车辆布局，再用 orientedTransform(from:) 修正整车可视朝向，同时继续复用同一份 wheel object overrides。
func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
    let carPosition = world.playerCar.transform.translation
    let vehicleLayout = resolvedPlayerVehicleLayout(for: world.playerCar.assetID)

    return RenderFrameSnapshot(
        clearColor: clearColor,
        camera: camera,
        meshInstances: [
            RenderMeshInstance(
                assetID: world.playerCar.assetID,
                transform: playerVehicleTransform(for: world.playerCar, layout: vehicleLayout),
                objectOverrides: playerVehicleObjectOverrides(for: world.playerCar, layout: vehicleLayout),
                submeshOverrides: []
            )
        ],
        raceHUD: raceHUDSnapshot(from: world),
        triangle: nil
    )
}

private func resolvedPlayerVehicleLayout(for assetID: RenderMeshAssetID) -> VehicleMeshLayout? {
    if assetID == playerVehicleAssetID {
        return playerVehicleLayout
    }

    return VehicleMeshLayout.fallback(for: assetID)
}

private func playerVehicleTransform(
    for playerCar: PlayerCarState,
    layout: VehicleMeshLayout?
) -> RenderTransform3D {
    layout?.orientedTransform(from: playerCar.transform) ?? playerCar.transform
}

private func playerVehicleObjectOverrides(
    for playerCar: PlayerCarState,
    layout: VehicleMeshLayout?
) -> [RenderMeshObjectOverride] {
    return layout?.objectOverrides(
        wheelSpinRadians: playerCar.wheelSpinRadians,
        frontWheelSteeringRadians: playerCar.frontWheelSteeringRadians
    ) ?? []
}
```

这里真正修掉的问题是：

- **游戏逻辑朝向** 继续保留在 `playerCar.transform`
- **车模可视朝向** 改由 `VehicleMeshLayout.orientedTransform(from:)` 负责修正

这样相机、投影、计圈、碰撞修正等游戏逻辑，不需要知道车模资产到底是朝 `+X` 还是 `-X`；只有场景装配层关心 mesh 的可视前向。

## 3. `CarPreviewEngine.swift`：预览路径也切到同一套前向修正规则

如果只修 `RacingSceneAssembler`，赛车路径会变正，但 preview 路径仍然会保留旧方向。这会导致：

- 预览里一套朝向
- 赛车里另一套朝向

这种做法虽然能暂时把赛车画面对齐，但会让同一资产在两条路径上的解释规则继续漂移，不符合“从根因修复”的要求。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: currentRenderFrameSnapshot() / makePreviewAssetDescriptor(for:using:)
// 修改前功能: preview 路径固定用 identity 作为整车 transform，且优先走 inferred(from:) 而不是共享 resolve(for:using:)。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        RenderMeshInstance(
            assetID: carAssetID,
            transform: .identity,
            objectOverrides: previewVehiclePose.objectOverrides(for: previewVehicleLayout),
            submeshOverrides: []
        )
    ],
    triangle: nil
)

let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
return PreviewAssetDescriptor(
    previewRig: makePreviewRig(from: asset.bounds),
    previewVehicleLayout: VehicleMeshLayout.inferred(from: asset)
        ?? VehicleMeshLayout.fallback(for: assetID)
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: currentRenderFrameSnapshot() / previewVehicleTransform() / makePreviewAssetDescriptor(for:using:)
// 修改后功能: preview 路径也通过共享车辆布局获取整车朝向修正，确保 preview 与 racing 对同一资产的前向解释一致。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        RenderMeshInstance(
            assetID: carAssetID,
            transform: previewVehicleTransform(),
            objectOverrides: previewVehiclePose.objectOverrides(for: previewVehicleLayout),
            submeshOverrides: []
        )
    ],
    triangle: nil
)

private func previewVehicleTransform() -> RenderTransform3D {
    previewVehicleLayout?.orientedTransform(from: .identity) ?? .identity
}

let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
return PreviewAssetDescriptor(
    previewRig: makePreviewRig(from: asset.bounds),
    previewVehicleLayout: VehicleMeshLayout.resolve(
        for: assetID,
        using: assetCatalog
    )
        ?? VehicleMeshLayout.fallback(for: assetID)
)
```

这样做之后，`CarPreviewEngine` 不再自己偷偷发明一套车辆解释规则，而是和 `RacingSceneAssembler` 共享同一套：

- 资产前向轴解释
- 前后轮分组
- 整车朝向修正

这让 preview 和 racing 两条路径对 `low_poly_car_1` 的理解重新收敛。

## 4. 本轮修复为什么不是“只加一个 180°”

从这轮最终 changes 可以看出，本轮没有只在 `RacingSceneAssembler` 或 `VehicleDynamicsSystem` 某处硬加一个：

```swift
rotationEulerRadians.y += .pi
```

而是把问题收口成“共享车辆布局要表达车模前向轴”。这么做的原因是：

1. 问题根因来自**资产本地前向**，不是赛车系统的世界朝向算法错误。
2. 只修赛车路径会让 preview 和 racing 对同一资产的解释继续分叉。
3. 车身朝向和前后轮分组本质上是同一个资产解释问题，应该放在一个地方处理。

因此，本轮最终修法是：

- 在 `VehicleMeshLayout` 中新增 `forwardAxis`
- 由 `forwardAxis` 同时控制
  - 轮组前后排序
  - 可视 `yaw` 修正
- 让 `RacingSceneAssembler` 与 `CarPreviewEngine` 同步依赖这套共享解释

## 5. 验证结果

### 5.1 静态检查与编译

```bash
# 文件路径: 本轮朝向修复的静态验证摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面保留的是本轮真实执行过的关键验证结论，不是示例文本。
ReadLints(
  GameEngine_Ver_2/Engine/VehicleMeshLayout.swift,
  GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift,
  GameEngine_Ver_2/Engine/CarPreviewEngine.swift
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

这些 warning 在本轮修复前已经存在，不是这次朝向修复新引入的问题。

### 5.2 视觉回归

本轮实际将新包重新安装到 `iPhone 17 Pro` 模拟器，并抓取了修复后的首屏画面。修复前，在跟车视角下看到的是**车头**；修复后，首屏画面已经变成：

- 相机位于车后方
- 画面中看到的是**车尾**
- HUD、赛道、虚拟滑块布局保持不变

也就是说，本轮修复没有破坏已有的：

- 赛车链路
- HUD
- 虚拟控制输入
- 赛道装配

而是只纠正了车辆 mesh 的可视朝向与前后轮分组解释。

## 6. 结论

这次修复的本质不是“把画面转过来”，而是：

> 为 `low_poly_car_1` 正式补上了共享的车辆本地前向定义，并让 preview / racing 两条路径统一复用这套解释。

更具体地说：

- **已完成**
  - 为共享车辆布局新增 `VehicleMeshForwardAxis`
  - 把 `low_poly_car_1` 定义为 `.negativeX` 前向
  - 修正 `low_poly_car_1` 的前后轮 fallback 分组
  - 让 `RacingSceneAssembler` 使用共享朝向修正
  - 让 `CarPreviewEngine` 使用同一套共享朝向修正
  - 完成 lints、双端编译和模拟器视觉回归

- **本轮没有做**
  - 没有修改 `VehicleDynamicsSystem` 的世界朝向推进逻辑
  - 没有修改赛道几何或相机跟随算法
  - 没有处理已有 actor-isolation warning
  - 没有提交 commit

到生成本记录后，工作区的真实状态如下：

```bash
# 文件路径: 本轮朝向修复记录生成后的工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录后的真实 changes；3 个代码文件仍保持未提交，本记录文件作为新的 commit_records 条目出现。
 M GameEngine_Ver_2/Engine/CarPreviewEngine.swift
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Engine/VehicleMeshLayout.swift
?? commit_records/20260420_163338_vehicle_forward_axis_orientation_fix.md
```
