# 20260417_153833_stage2_3d_scene_snapshot_contract

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 2：升级 3D 场景快照契约”实施后，本轮工作区里的实际代码改动。
- 文件名前缀时间戳 `20260417_153833` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码，以及阶段 2 完成时已经拿到的构建 / lint 验证结论，但没有直接粘贴原始 `git diff`。
- 当前工作区还存在阶段 1 的未提交 changes；为避免把不同阶段混在一起，本记录只覆盖与阶段 2 直接相关的 4 个文件：`GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`、`GameEngine_Ver_2/Engine/CarPreviewEngine.swift`、`GameEngine_Ver_2/Engine/TriangleDemoEngine.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift`。
- 本阶段完成的是“3D scene snapshot 契约 + 首个 producer + 兼容 fallback 说明”，还没有进入阶段 3 的 mesh Metal pipeline，也还没有把平台装配切到 `CarPreviewEngine`。

## 当前改动概览

```bash
# 文件路径: 工作区状态（仅阶段 2 相关路径）
# 函数/命令: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/CarPreviewEngine.swift" "GameEngine_Ver_2/Engine/TriangleDemoEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift"
# 功能说明: 下面是生成本记录前，与阶段 2 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
?? GameEngine_Ver_2/Engine/CarPreviewEngine.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（仅阶段 2 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Engine/TriangleDemoEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift"
# 功能说明: `CarPreviewEngine.swift` 是当前未跟踪新文件，所以不在下面这段 `git diff --stat` 统计内。
 GameEngine_Ver_2/Engine/TriangleDemoEngine.swift   |   4 +
 .../Rendering/Metal/SceneMetalRenderer.swift       |   3 +
 .../Runtime/Rendering/RenderFrameSnapshot.swift    | 106 +++++++++++++++++++--
 3 files changed, 107 insertions(+), 6 deletions(-)
```

## 1. `RenderFrameSnapshot.swift`：从 triangle-only 快照升级为正式 3D scene contract

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderFrameSnapshot
// 修改前功能: snapshot 只有 `clearColor + triangle`，只能服务当前 demo triangle，不能描述相机和 mesh 实例。
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderVector3 / struct RenderTransform3D / struct RenderCamera3D / struct RenderMeshAssetID / struct RenderMeshSubmeshOverride / struct RenderMeshInstance / struct RenderFrameSnapshot
// 修改后功能: 新增最小 3D 场景描述类型，并把 `RenderFrameSnapshot` 扩展为 `clearColor + camera + meshInstances + triangle(fallback)`。
struct RenderVector3: Equatable {
    var x: Float
    var y: Float
    var z: Float

    static let zero = RenderVector3(x: 0, y: 0, z: 0)
    static let one = RenderVector3(x: 1, y: 1, z: 1)
    static let unitY = RenderVector3(x: 0, y: 1, z: 0)

    static func + (lhs: RenderVector3, rhs: RenderVector3) -> RenderVector3 {
        RenderVector3(
            x: lhs.x + rhs.x,
            y: lhs.y + rhs.y,
            z: lhs.z + rhs.z
        )
    }

    static func - (lhs: RenderVector3, rhs: RenderVector3) -> RenderVector3 {
        RenderVector3(
            x: lhs.x - rhs.x,
            y: lhs.y - rhs.y,
            z: lhs.z - rhs.z
        )
    }
}

struct RenderTransform3D: Equatable {
    var translation: RenderVector3 = .zero
    var rotationEulerRadians: RenderVector3 = .zero
    var scale: RenderVector3 = .one

    static let identity = RenderTransform3D()
}

struct RenderCamera3D: Equatable {
    var position: RenderVector3
    var target: RenderVector3
    var up: RenderVector3 = .unitY
    var verticalFieldOfViewRadians: Float = .pi / 4
    var nearZ: Float = 0.1
    var farZ: Float = 100
}

struct RenderMeshAssetID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let lowPolyCar1 = RenderMeshAssetID(rawValue: "low_poly_car_1")
}

struct RenderMeshSubmeshOverride: Equatable {
    var submeshID: String
    var isHidden: Bool = false
}

struct RenderMeshInstance: Equatable {
    var assetID: RenderMeshAssetID
    var transform: RenderTransform3D = .identity
    var submeshOverrides: [RenderMeshSubmeshOverride] = []
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var triangle: RenderTrianglePrimitive? = nil
}
```

变更说明：

- 这次真正改变的是 runtime 和 renderer 之间的主契约，不再只有一个临时 triangle primitive。
- `meshInstances` 明确只传 `assetID + transform + submeshOverrides`，没有把顶点和索引每帧塞进 snapshot，保持 engine / renderer 解耦。
- `triangle` 没被立刻删掉，而是降级成兼容 fallback，避免阶段 2 一做完就把当前能跑通的三角形路径打断。

## 2. `CarPreviewEngine.swift`：新增第一个正式产出 3D scene contract 的 engine

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；项目里还没有一个专门输出 `camera + meshInstances` 的 engine。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: final class CarPreviewEngine
// 修改后功能: 新增车模预览 engine，负责输出一个围绕 `low_poly_car_1` 的相机和一个 mesh 实例，并根据导入资产 bounds 自动决定预览机位。
import Foundation

@MainActor
final class CarPreviewEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private struct PreviewRig {
        var target: RenderVector3
        var orbitRadius: Float
        var orbitHeight: Float
    }

    private let clearColor: RenderClearColor
    private let carAssetID: RenderMeshAssetID
    private let orbitAngularVelocityRadiansPerSecond: Float
    private let previewRig: PreviewRig
    private var orbitRadians: Float = .pi * 0.2

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.08,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        carAssetID: RenderMeshAssetID = .lowPolyCar1,
        orbitAngularVelocityRadiansPerSecond: Float = .pi / 8,
        assetCatalog: MeshAssetCatalog? = nil
    ) {
        self.clearColor = clearColor
        self.carAssetID = carAssetID
        self.orbitAngularVelocityRadiansPerSecond = orbitAngularVelocityRadiansPerSecond

        let resolvedCatalog = assetCatalog ?? (try? MeshAssetCatalog())
        self.previewRig = Self.makePreviewRig(
            for: carAssetID,
            using: resolvedCatalog
        )
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        advancePreview(deltaTime: deltaTime)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        // Stage 2 先保持被动预览；后续如果要接车库交互或赛车逻辑，再在这里扩输入语义。
        advancePreview(deltaTime: deltaTime)
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        let camera = RenderCamera3D(
            position: orbitCameraPosition(),
            target: previewRig.target,
            up: .unitY,
            verticalFieldOfViewRadians: .pi / 4,
            nearZ: 0.1,
            farZ: max(previewRig.orbitRadius * 6, 50)
        )

        return RenderFrameSnapshot(
            clearColor: clearColor,
            camera: camera,
            meshInstances: [
                RenderMeshInstance(
                    assetID: carAssetID,
                    transform: .identity,
                    submeshOverrides: []
                )
            ],
            triangle: nil
        )
    }

    private func advancePreview(deltaTime: TimeInterval) {
        let deltaRadians = orbitAngularVelocityRadiansPerSecond * Float(deltaTime)
        orbitRadians = normalizedAngle(orbitRadians + deltaRadians)
    }

    private func orbitCameraPosition() -> RenderVector3 {
        let offset = RenderVector3(
            x: sin(orbitRadians) * previewRig.orbitRadius,
            y: previewRig.orbitHeight,
            z: cos(orbitRadians) * previewRig.orbitRadius
        )
        return previewRig.target + offset
    }

    private func normalizedAngle(_ angle: Float) -> Float {
        let fullTurn = Float.pi * 2
        var wrapped = angle.truncatingRemainder(dividingBy: fullTurn)

        if wrapped < 0 {
            wrapped += fullTurn
        }

        return wrapped
    }

    private static func makePreviewRig(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> PreviewRig {
        guard let assetCatalog,
              let asset = try? assetCatalog.loadAsset(id: assetID.rawValue) else {
            return PreviewRig(
                target: RenderVector3(x: 0, y: 0.75, z: 0),
                orbitRadius: 6,
                orbitHeight: 2.6
            )
        }

        return makePreviewRig(from: asset.bounds)
    }

    private static func makePreviewRig(from bounds: MeshBounds) -> PreviewRig {
        let sizeX = bounds.max.x - bounds.min.x
        let sizeY = bounds.max.y - bounds.min.y
        let sizeZ = bounds.max.z - bounds.min.z
        let maxExtent = max(sizeX, max(sizeY, sizeZ))
        let center = RenderVector3(
            x: (bounds.min.x + bounds.max.x) * 0.5,
            y: (bounds.min.y + bounds.max.y) * 0.5,
            z: (bounds.min.z + bounds.max.z) * 0.5
        )

        return PreviewRig(
            target: center,
            orbitRadius: max(maxExtent * 1.8, 4.5),
            orbitHeight: max(center.y + sizeY * 0.9, 2)
        )
    }
}
```

变更说明：

- 这是阶段 2 新增的“第一个正式 producer”，说明新的 snapshot 契约不是只停留在数据结构层，而是已经有 engine 真实产出它。
- 预览相机不是写死一个拍摄点，而是优先读 `MeshAssetCatalog` 里的 bounds，按模型实际包围盒去算 `target / orbitRadius / orbitHeight`，避免不同原点或尺寸的模型被拍偏。
- `triangle: nil` 是有意为之，表示这个 engine 走的是新 3D contract，而不是借壳继续喂旧 triangle path。

## 3. `TriangleDemoEngine.swift`：显式退居为兼容 fallback

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
// 函数/作用域: final class TriangleDemoEngine / func currentRenderFrameSnapshot()
// 修改前功能: 仍然只返回 `clearColor + triangle`，类注释里也还没有显式声明自己在阶段 2 之后只是兼容路径。
@MainActor
/// Temporary demo engine that proves the runtime-to-renderer handoff.
/// Stage 0 keeps it around as a known-good reference, but future car preview
/// and full racing gameplay should move into dedicated engines that still
/// publish their scene data through `RenderableEngineCore`.
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        RenderFrameSnapshot(
            clearColor: clearColor,
            triangle: RenderTrianglePrimitive(
                vertices: triangleVertices,
                transform: RenderTransform2D(rotationRadians: rotationRadians),
                color: triangleColor
            )
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
// 函数/作用域: final class TriangleDemoEngine / func currentRenderFrameSnapshot()
// 修改后功能: 保留三角形演示引擎，但显式标注其兼容 fallback 身份，并把新加的 `camera` / `meshInstances` 字段明确置空。
@MainActor
/// Temporary demo engine that proves the runtime-to-renderer handoff.
/// Stage 0 keeps it around as a known-good reference, but future car preview
/// and full racing gameplay should move into dedicated engines that still
/// publish their scene data through `RenderableEngineCore`.
/// Stage 2 leaves this type in place only as a compatibility fallback until the
/// mesh scene path replaces the legacy triangle renderer.
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        RenderFrameSnapshot(
            clearColor: clearColor,
            camera: nil,
            meshInstances: [],
            triangle: RenderTrianglePrimitive(
                vertices: triangleVertices,
                transform: RenderTransform2D(rotationRadians: rotationRadians),
                color: triangleColor
            )
        )
    }
}
```

变更说明：

- 这里没有把 `TriangleDemoEngine` 删除，因为阶段 3 之前 renderer 还没切到 mesh path。
- 真正重要的是把它从“临时 demo 但还在主路径里”改成“明确的兼容 fallback”，并且在 snapshot 上显式交代 `camera == nil`、`meshInstances.isEmpty`。

## 4. `SceneMetalRenderer.swift`：明确 renderer 还停留在 triangle fallback，不误消费新 3D 字段

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: func encodePendingFrame(matching:into:)
// 修改前功能: 运行时行为本来就只消费 `triangle`，但代码里还没把“阶段 2 已有 3D contract、renderer 仍故意不处理它”写明。
func encodePendingFrame(
    matching envelope: CombinedMetalFrameEnvelope,
    into encoder: MTLRenderCommandEncoder
) {
    // Keep the actual scene data lookup here so future mesh rendering still
    // consumes only immutable frame snapshots plus asset-store state.
    guard let pendingFrame,
          pendingFrame.frameIndex == envelope.frameIndex,
          let triangle = pendingFrame.renderFrameSnapshot?.triangle,
          let sceneViewport = sceneViewport(in: envelope.viewportLayout),
          let clippedViewportRect = clippedViewportRect(
              rectPxTopLeft: sceneViewport.rectPxTopLeft,
              drawablePixelSize: envelope.drawablePixelSize
          ),
          let metalViewport = metalViewport(for: clippedViewportRect),
          let scissorRect = scissorRect(for: clippedViewportRect) else {
        return
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: func encodePendingFrame(matching:into:)
// 修改后功能: 不改当前 triangle 编码行为，只补充阶段边界说明，明确 `camera + meshInstances` 已进入 snapshot，但 renderer 要等阶段 3 才正式消费。
func encodePendingFrame(
    matching envelope: CombinedMetalFrameEnvelope,
    into encoder: MTLRenderCommandEncoder
) {
    // Keep the actual scene data lookup here so future mesh rendering still
    // consumes only immutable frame snapshots plus asset-store state.
    // Stage 2 already introduces `camera + meshInstances` on the snapshot,
    // but this renderer intentionally stays on the legacy triangle fallback
    // until the dedicated mesh pipeline lands in Stage 3.
    guard let pendingFrame,
          pendingFrame.frameIndex == envelope.frameIndex,
          let triangle = pendingFrame.renderFrameSnapshot?.triangle,
          let sceneViewport = sceneViewport(in: envelope.viewportLayout),
          let clippedViewportRect = clippedViewportRect(
              rectPxTopLeft: sceneViewport.rectPxTopLeft,
              drawablePixelSize: envelope.drawablePixelSize
          ),
          let metalViewport = metalViewport(for: clippedViewportRect),
          let scissorRect = scissorRect(for: clippedViewportRect) else {
        return
    }
}
```

变更说明：

- 这里没有偷着加半套 mesh 渲染逻辑，也没有让 renderer 去猜测 `meshInstances` 的含义。
- 阶段 2 的目标是先把契约和 producer 立住，而 renderer 明确保持旧行为，避免在同一阶段把“数据契约升级”和“GPU 管线替换”搅成一团。

## 5. 本轮没有发生的改动

- 本轮没有修改 `GameEngine_Ver_2/Engine/EngineCore.swift`；阶段 0 已经把 engine / snapshot 边界的注释补齐，阶段 2 实际变更集中在 snapshot 本身、一个新 engine，以及旧路径的兼容说明。
- 本轮没有新增 mesh Metal pipeline、深度缓冲、GPU mesh asset store，也没有让 `SceneMetalRenderer` 真正消费 `camera + meshInstances`；这些都属于阶段 3。
- 本轮没有替换平台装配层里的 `TriangleDemoEngine`，所以 macOS / iOS 实际运行路径还没有切到车模预览 engine；这属于阶段 4。

## 验证结论

- 阶段 2 代码修改完成时，已做过对应代码文件的 lint 检查，没有新增诊断。
- 阶段 2 代码修改完成时，已做过 macOS 构建验证，结果为 `BUILD SUCCEEDED`。
- 本次新增的只是记录文件，没有再次修改阶段 2 的 Swift 代码。
