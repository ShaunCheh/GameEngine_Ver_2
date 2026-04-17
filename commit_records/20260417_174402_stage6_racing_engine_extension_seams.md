# 20260417_174402_stage6_racing_engine_extension_seams

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 6：为完整赛车引擎预留扩展点”实施后，本轮工作区里的实际代码改动与验证结果。
- 文件名前缀时间戳 `20260417_174402` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码、构建日志和运行日志，但没有直接粘贴原始 `git diff`。
- 本记录仅覆盖这次阶段 6 直接改到的 4 个文件：`GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift`、`GameEngine_Ver_2/Engine/CarPreviewEngine.swift`。
- 本阶段完成的是“把 imported mesh 的 object 层级正式接进 scene contract 与 mesh draw 主链，为后续车轮自转、前轮转向、损坏件替换和碰撞体调试预留稳定 seam”，而不是新增一条“赛车专用渲染链”。

## 当前改动概览

```bash
# 文件路径: 阶段 6 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short -- "GameEngine_Ver_2/Engine/CarPreviewEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift"
# 功能说明: 下面是生成本记录前，与阶段 6 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/CarPreviewEngine.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 6 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/CarPreviewEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift"
# 功能说明: 下面是本轮阶段 6 代码改动的文件级增量统计。
 GameEngine_Ver_2/Engine/CarPreviewEngine.swift     | 125 +++++++++++++++++++--
 .../Runtime/Rendering/Metal/MeshAssetStore.swift   |  15 +++
 .../Runtime/Rendering/Metal/MeshPipeline.swift     |  95 +++++++++++++---
 .../Runtime/Rendering/RenderFrameSnapshot.swift    |  17 ++-
 4 files changed, 221 insertions(+), 31 deletions(-)
```

## 支撑事实：当前导入资源已经保留 object 层级

阶段 6 之所以可以把“车轮 / 车身 / 损坏件”扩展点接进正式主链，不是凭空假设层级存在，而是因为构建期导入产物里已经保留了 object 信息。`low_poly_car_1.meshasset.json` 当前就包含 `car2` 和 4 个 wheel object，对应 submesh 也带着 `objectID`。

```bash
# 文件路径: GameEngine_Ver_2/Assets/RuntimeMeshes/low_poly_car_1.meshasset.json
# 函数/命令: rg "objects|submeshIDs|objectID" ...
# 功能说明: 下面摘录的是运行时 mesh 资源中与阶段 6 相关的 object 层级事实；本轮没有修改该文件，但阶段 6 正式消费了这层结构。
"objects" : [
  {
    "displayName" : "car2",
    "id" : "car2",
    "submeshIDs" : [
      "car2__material_car2"
    ]
  },
  {
    "displayName" : "whell.003",
    "id" : "whell_003",
    "submeshIDs" : [
      "whell_003__material_car2"
    ]
  },
  {
    "displayName" : "whell.002",
    "id" : "whell_002",
    "submeshIDs" : [
      "whell_002__material_car2"
    ]
  },
  {
    "displayName" : "whell.001",
    "id" : "whell_001",
    "submeshIDs" : [
      "whell_001__material_car2"
    ]
  },
  {
    "displayName" : "whell",
    "id" : "whell",
    "submeshIDs" : [
      "whell__material_car2"
    ]
  }
]
```

## 1. `RenderFrameSnapshot.swift`：把 object 层级局部变换纳入正式 scene contract

阶段 5 结束时，`RenderMeshInstance` 仍只有整车级 `transform` 和 submesh 级隐藏覆盖。这意味着后续车轮自转、前轮转向、损坏件局部替换如果想落地，要么去污染 renderer，要么再造一套新的 renderer-facing scene shape。阶段 6 的第一步就是把 object-local override 直接加进正式 snapshot contract。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderMeshSubmeshOverride / struct RenderMeshInstance
// 修改前功能: `RenderMeshInstance` 只支持整实例变换和 submesh 级隐藏，不具备 object 级局部姿态扩展点。
struct RenderMeshSubmeshOverride: Equatable {
    var submeshID: String
    var isHidden: Bool = false
}

struct RenderMeshInstance: Equatable {
    var assetID: RenderMeshAssetID
    var transform: RenderTransform3D = .identity
    var submeshOverrides: [RenderMeshSubmeshOverride] = []
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderMeshObjectOverride / struct RenderMeshInstance
// 修改后功能: 新增 object 级局部变换与隐藏覆盖，让后续车轮 / 转向 / 损坏件演化继续复用正式 scene contract，而不是再造第二套 renderer-facing 结构。
struct RenderMeshSubmeshOverride: Equatable {
    var submeshID: String
    var isHidden: Bool = false
}

struct RenderMeshObjectOverride: Equatable {
    var objectID: String
    var transform: RenderTransform3D = .identity
    var isHidden: Bool = false
}

struct RenderMeshInstance: Equatable {
    var assetID: RenderMeshAssetID
    var transform: RenderTransform3D = .identity
    var objectOverrides: [RenderMeshObjectOverride] = []
    var submeshOverrides: [RenderMeshSubmeshOverride] = []
}
```

这一步是阶段 6 最关键的边界修正：后续正式 `RacingGameEngine` 可以继续通过 `currentRenderFrameSnapshot()` 发布 wheel / steering / damage 等局部对象姿态，而不是把这些逻辑直接塞进 `MeshPipeline` 或 host view。

## 2. `MeshAssetStore.swift`：把 importer 的 object bounds 转成 renderer 可消费的 pivot 数据

仅仅在 snapshot 里加 `objectOverrides` 还不够，renderer 侧也必须知道“object 要绕哪里转”。阶段 6 在 `MeshAssetStore.GPUAsset` 上补了 `objectPivotsByID`，并把 importer 导出的 `runtimeAsset.objects` 转成 pivot map，继续保持“engine 只发 asset ID / scene contract，GPU 资源与 draw metadata 仍由 renderer 持有”的边界。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
// 函数/作用域: struct GPUAsset / private func makeGPUAsset(from:assetID:)
// 修改前功能: GPU 资产只缓存 vertex/index/submesh 信息；renderer 虽然能知道 submesh 属于哪个 object，但拿不到 object pivot。
struct GPUAsset {
    var assetID: RenderMeshAssetID
    var bounds: MeshBounds
    var vertexBuffer: MTLBuffer
    var indexBuffer: MTLBuffer
    var submeshes: [GPUSubmesh]
}

private func makeGPUAsset(
    from runtimeAsset: MeshRuntimeAsset,
    assetID: RenderMeshAssetID
) -> GPUAsset? {
    // ... 省略顶点 / 索引 buffer 与 submesh 构建 ...

    return GPUAsset(
        assetID: assetID,
        bounds: runtimeAsset.bounds,
        vertexBuffer: vertexBuffer,
        indexBuffer: indexBuffer,
        submeshes: submeshes
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
// 函数/作用域: struct GPUAsset / private func makeGPUAsset(from:assetID:)
// 修改后功能: 在 renderer-owned GPUAsset 中补上 `objectPivotsByID`，把构建期导出的 object bounds 中心转成运行时 object pivot，供 mesh pipeline 做 object-local 变换。
struct GPUAsset {
    var assetID: RenderMeshAssetID
    var bounds: MeshBounds
    var vertexBuffer: MTLBuffer
    var indexBuffer: MTLBuffer
    var objectPivotsByID: [String: SIMD3<Float>]
    var submeshes: [GPUSubmesh]
}

private func makeGPUAsset(
    from runtimeAsset: MeshRuntimeAsset,
    assetID: RenderMeshAssetID
) -> GPUAsset? {
    // ... 省略顶点 / 索引 buffer 与 submesh 构建 ...

    let objectPivotsByID = Dictionary(
        uniqueKeysWithValues: runtimeAsset.objects.map { object in
            (
                object.id,
                SIMD3(
                    (object.bounds.min.x + object.bounds.max.x) * 0.5,
                    (object.bounds.min.y + object.bounds.max.y) * 0.5,
                    (object.bounds.min.z + object.bounds.max.z) * 0.5
                )
            )
        }
    )

    return GPUAsset(
        assetID: assetID,
        bounds: runtimeAsset.bounds,
        vertexBuffer: vertexBuffer,
        indexBuffer: indexBuffer,
        objectPivotsByID: objectPivotsByID,
        submeshes: submeshes
    )
}
```

这一步让 `MeshAssetStore` 成为阶段 6 继续向前扩展的正式资源 seam：以后即便引入异步加载、LOD、缓存淘汰或多车复用，engine 也仍然不需要知道 object pivot 如何映射到 GPU draw 数据。

## 3. `MeshPipeline.swift`：从“整车一份 model matrix”升级为“按 object pivot 绘制”

阶段 5 的 `MeshPipeline` 会先算一份整车 `frameUniforms`，然后对所有 submesh 统一使用这份 matrix。这对于静态预览足够，但对阶段 6 来说不够，因为 wheel object 如果要自转，必须围绕各自的局部 pivot 做变换，而不是绕整车原点转。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: func encode(...) / private func frameUniforms(for:camera:viewportSize:)
// 修改前功能: 整个 mesh instance 只计算一份 `frameUniforms`，所有 submesh 共用同一个 `worldFromModel`，无法表达 object 级局部姿态。
func encode(
    meshAsset: MeshAssetStore.GPUAsset,
    meshInstance: RenderMeshInstance,
    camera: RenderCamera3D,
    viewportRectPxTopLeft: CGRect,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let pipelineState = pipelineState(
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat
    ),
    let frameUniforms = frameUniforms(
        for: meshInstance,
        camera: camera,
        viewportSize: viewportRectPxTopLeft.size
    ) else {
        return
    }

    let hiddenSubmeshIDs = Set(
        meshInstance.submeshOverrides
            .filter(\.isHidden)
            .map(\.submeshID)
    )

    encoder.setRenderPipelineState(pipelineState)
    encoder.setDepthStencilState(depthStencilState)
    encoder.setCullMode(.none)
    encoder.setFrontFacing(.counterClockwise)
    encoder.setVertexBuffer(meshAsset.vertexBuffer, offset: 0, index: 0)

    withUnsafeBytes(of: frameUniforms) { uniformBytes in
        guard let baseAddress = uniformBytes.baseAddress else {
            return
        }

        encoder.setVertexBytes(
            baseAddress,
            length: uniformBytes.count,
            index: 1
        )
    }

    for submesh in meshAsset.submeshes where !hiddenSubmeshIDs.contains(submesh.id) {
        // ... 省略材质 uniform ...
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: submesh.indexCount,
            indexType: .uint32,
            indexBuffer: meshAsset.indexBuffer,
            indexBufferOffset: submesh.indexBufferOffset
        )
    }
}

private func frameUniforms(
    for meshInstance: RenderMeshInstance,
    camera: RenderCamera3D,
    viewportSize: CGSize
) -> MeshFrameUniforms? {
    guard viewportSize.width > 0, viewportSize.height > 0 else {
        return nil
    }

    let worldFromModel = modelMatrix(for: meshInstance.transform)
    let aspect = Float(viewportSize.width / viewportSize.height)
    let clipFromWorld = projectionMatrix(for: camera, aspect: aspect) * viewMatrix(for: camera)

    return MeshFrameUniforms(
        clipFromModel: clipFromWorld * worldFromModel,
        worldNormalFromModel: normalMatrix(from: worldFromModel)
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: func encode(...) / private func frameUniforms(...) / private func objectTransformMatrix(...)
// 修改后功能: 按 objectID 缓存 draw state；每个 object 都可消费独立 `RenderMeshObjectOverride`，并绕 imported object pivot 应用局部变换后再 draw。
private enum ObjectDrawState {
    case hidden
    case visible(MeshFrameUniforms)
}

func encode(
    meshAsset: MeshAssetStore.GPUAsset,
    meshInstance: RenderMeshInstance,
    camera: RenderCamera3D,
    viewportRectPxTopLeft: CGRect,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let pipelineState = pipelineState(
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat
    ) else {
        return
    }

    let hiddenSubmeshIDs = Set(
        meshInstance.submeshOverrides
            .filter(\.isHidden)
            .map(\.submeshID)
    )
    let objectOverridesByID = meshInstance.objectOverrides.reduce(
        into: [String: RenderMeshObjectOverride]()
    ) { partialResult, objectOverride in
        partialResult[objectOverride.objectID] = objectOverride
    }
    var objectDrawStates: [String: ObjectDrawState] = [:]

    encoder.setRenderPipelineState(pipelineState)
    encoder.setDepthStencilState(depthStencilState)
    encoder.setCullMode(.none)
    encoder.setFrontFacing(.counterClockwise)
    encoder.setVertexBuffer(meshAsset.vertexBuffer, offset: 0, index: 0)

    for submesh in meshAsset.submeshes where !hiddenSubmeshIDs.contains(submesh.id) {
        let drawState: ObjectDrawState
        if let cachedDrawState = objectDrawStates[submesh.objectID] {
            drawState = cachedDrawState
        } else {
            let objectOverride = objectOverridesByID[submesh.objectID]
            let resolvedDrawState: ObjectDrawState
            if objectOverride?.isHidden == true {
                resolvedDrawState = .hidden
            } else if let frameUniforms = frameUniforms(
                for: meshInstance,
                objectTransform: objectOverride?.transform ?? .identity,
                objectPivot: meshAsset.objectPivotsByID[submesh.objectID],
                camera: camera,
                viewportSize: viewportRectPxTopLeft.size
            ) {
                resolvedDrawState = .visible(frameUniforms)
            } else {
                continue
            }

            objectDrawStates[submesh.objectID] = resolvedDrawState
            drawState = resolvedDrawState
        }

        guard case .visible(let frameUniforms) = drawState else {
            continue
        }

        withUnsafeBytes(of: frameUniforms) { uniformBytes in
            guard let baseAddress = uniformBytes.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: uniformBytes.count,
                index: 1
            )
        }

        // ... 省略材质 uniform ...
        encoder.drawIndexedPrimitives(
            type: .triangle,
            indexCount: submesh.indexCount,
            indexType: .uint32,
            indexBuffer: meshAsset.indexBuffer,
            indexBufferOffset: submesh.indexBufferOffset
        )
    }
}

private func frameUniforms(
    for meshInstance: RenderMeshInstance,
    objectTransform: RenderTransform3D,
    objectPivot: SIMD3<Float>?,
    camera: RenderCamera3D,
    viewportSize: CGSize
) -> MeshFrameUniforms? {
    guard viewportSize.width > 0, viewportSize.height > 0 else {
        return nil
    }

    let worldFromAsset = modelMatrix(for: meshInstance.transform)
    let assetFromObject = objectTransformMatrix(
        for: objectTransform,
        around: objectPivot ?? .zero
    )
    let worldFromModel = worldFromAsset * assetFromObject
    let aspect = Float(viewportSize.width / viewportSize.height)
    let clipFromWorld = projectionMatrix(for: camera, aspect: aspect) * viewMatrix(for: camera)

    return MeshFrameUniforms(
        clipFromModel: clipFromWorld * worldFromModel,
        worldNormalFromModel: normalMatrix(from: worldFromModel)
    )
}

private func objectTransformMatrix(
    for transform: RenderTransform3D,
    around pivot: SIMD3<Float>
) -> simd_float4x4 {
    translationMatrix(for: pivot)
        * modelMatrix(for: transform)
        * translationMatrix(for: -pivot)
}
```

这一步是真正把阶段 6 seam 落到 draw 路径上：以后无论 wheel spin、front-wheel steering 还是 collision/debug object，都继续在现有 `MeshPipeline` 主链里消费 object-local snapshot 数据，不会倒退成 renderer 特判。

## 4. `CarPreviewEngine.swift`：把预览车模升级成“已有 vehicle pose seam 的正式主干切片”

阶段 5 的 `CarPreviewEngine` 已经能输出 camera + mesh instance，但内部仍只是“一个整车预览 rig”。这意味着后续如果直接加赛车玩法，很容易又把 wheel / steering / garage 逻辑拆到别处。阶段 6 在 engine 内部补上 preview vehicle layout / pose seam，并把 importer asset 的 wheel object 识别出来，经由 `objectOverrides` 输出给 renderer。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: 属性定义区 / currentRenderFrameSnapshot() / private static func makePreviewRig(...)
// 修改前功能: 预览 engine 只关心整体预览 rig；snapshot 里只输出一个整车级 mesh instance，没有 object 级局部姿态扩展点。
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

    private static func makePreviewRig(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> PreviewRig {
        // ... 只根据 asset bounds 计算预览相机 rig ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: PreviewVehicleLayout / PreviewVehiclePose / currentRenderFrameSnapshot() / makePreviewAssetDescriptor(...) / makePreviewVehicleLayout(from:)
// 修改后功能: engine 内部正式拥有 preview vehicle layout / pose seam；通过识别 imported wheel object，输出 objectOverrides，为后续 `RacingGameEngine` 的 wheel / steering / damage 姿态扩展铺路。
final class CarPreviewEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private struct PreviewRig {
        var target: RenderVector3
        var orbitRadius: Float
        var orbitHeight: Float
    }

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

            let frontWheelOverrides = layout.frontWheelObjectIDs.map { objectID in
                RenderMeshObjectOverride(
                    objectID: objectID,
                    transform: wheelTransform(steeringRadians: frontWheelSteeringRadians)
                )
            }
            let rearWheelOverrides = layout.rearWheelObjectIDs.map { objectID in
                RenderMeshObjectOverride(
                    objectID: objectID,
                    transform: wheelTransform(steeringRadians: 0)
                )
            }

            return frontWheelOverrides + rearWheelOverrides
        }
    }

    private struct PreviewAssetDescriptor {
        var previewRig: PreviewRig
        var previewVehicleLayout: PreviewVehicleLayout?
    }

    private let clearColor: RenderClearColor
    private let carAssetID: RenderMeshAssetID
    private let orbitAngularVelocityRadiansPerSecond: Float
    private let previewRig: PreviewRig
    private let previewVehicleLayout: PreviewVehicleLayout?
    private var previewVehiclePose = PreviewVehiclePose()
    private var orbitRadians: Float = .pi * 0.2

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
                    objectOverrides: previewVehiclePose.objectOverrides(for: previewVehicleLayout),
                    submeshOverrides: []
                )
            ],
            triangle: nil
        )
    }

    private static func makePreviewAssetDescriptor(
        for assetID: RenderMeshAssetID,
        using assetCatalog: MeshAssetCatalog?
    ) -> PreviewAssetDescriptor {
        guard let assetCatalog else {
            return PreviewAssetDescriptor(
                previewRig: PreviewRig(
                    target: RenderVector3(x: 0, y: 0.75, z: 0),
                    orbitRadius: 6,
                    orbitHeight: 2.6
                ),
                previewVehicleLayout: nil
            )
        }

        do {
            let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
            return PreviewAssetDescriptor(
                previewRig: makePreviewRig(from: asset.bounds),
                previewVehicleLayout: makePreviewVehicleLayout(from: asset)
            )
        } catch {
            return PreviewAssetDescriptor(
                previewRig: PreviewRig(
                    target: RenderVector3(x: 0, y: 0.75, z: 0),
                    orbitRadius: 6,
                    orbitHeight: 2.6
                ),
                previewVehicleLayout: nil
            )
        }
    }

    private static func makePreviewVehicleLayout(from asset: MeshRuntimeAsset) -> PreviewVehicleLayout? {
        let wheelObjects = asset.objects
            .filter(isWheelObject)
            .sorted(by: { objectCenterX($0.bounds) > objectCenterX($1.bounds) })
        guard wheelObjects.count >= 2 else {
            return nil
        }

        let frontWheelCount = wheelObjects.count / 2
        let frontWheelObjectIDs = wheelObjects.prefix(frontWheelCount).map(\.id)
        let rearWheelObjectIDs = wheelObjects.dropFirst(frontWheelCount).map(\.id)

        return PreviewVehicleLayout(
            frontWheelObjectIDs: frontWheelObjectIDs,
            rearWheelObjectIDs: rearWheelObjectIDs
        )
    }
}
```

这里有两个阶段 6 的关键信号：

- `CarPreviewEngine` 仍然只是当前可运行切片，没有直接跳成完整 `RacingGameEngine`，因此没有破坏当前稳定预览链。
- 但 engine 内部已经有正式的 vehicle layout / pose seam，后续进入车轮自转、前轮转向、赛道和动力学阶段时，不需要再推翻 `currentRenderFrameSnapshot()` 的输出形状。

## 5. 本轮没有发生的改动

- 本轮没有修改 `GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift`。阶段 6 的 object seam 被限制在 `RenderFrameSnapshot -> MeshAssetStore -> MeshPipeline` 现有主链内部，没有反向污染 scene renderer 的职责边界。
- 本轮没有修改 `GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift`。`CombinedMetalFrameDrawer` 仍然是唯一 present 出口，没有回退到多 presenter。
- 本轮没有改 host view、平台装配层或运行时 OBJ 解析路径。
- 本轮没有修改 `GameEngine_Ver_2/Assets/RuntimeMeshes/*.json`；阶段 6 只是正式消费 importer 已经导出的 object 层级，没有改变导入产物本身。
- 本轮没有新增 `RacingGameEngine.swift`。阶段 6 做的是 seam 预留，不是提前把完整赛车玩法塞进当前预览引擎。

## 验证结论

```bash
# 文件路径: GameEngine_Ver_2.xcodeproj 构建验证
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination ...
# 功能说明: 下面是阶段 6 完成后的关键构建回归结果。
xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 结果: BUILD SUCCEEDED

xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: macOS 运行时验证（GameEngine_Ver_2.app）
# 函数/命令: open -n ".../GameEngine_Ver_2.app" / screencapture / log show --predicate "process == 'GameEngine_Ver_2'"
# 功能说明: 下面摘录的是阶段 6 运行验证的关键证据；截图中车模正常显示，日志中资产加载与 present 持续发生，说明 object override 接入后没有打坏正式 scene path。
2026-04-17 17:29:16.357 ... [MeshAssetStore] kind=assetLoaded assetID=low_poly_car_1 submeshCount=5 vertexBytes=136992 indexBytes=45576
2026-04-17 17:35:24.354 ... [CombinedMetalFrameDrawer] kind=presentedFrame frame=1560 viewportCount=1 drawablePixelSize=(1280.0,840.0)
2026-04-17 17:35:36.253 ... [CombinedMetalFrameDrawer] kind=presentedFrame frame=1680 viewportCount=1 drawablePixelSize=(1280.0,840.0)
2026-04-17 17:35:49.583 ... [CombinedMetalFrameDrawer] kind=presentedFrame frame=2400 viewportCount=1 drawablePixelSize=(1280.0,840.0)
```

补充结论：

- 阶段 6 运行截图中，车模仍正常显示，没有因为 object pivot / object override 接入而出现空白帧、炸裂几何或错误剔除。
- 日志中可以看到 `assetLoaded` 与持续 `presentedFrame`，说明 stage 6 依旧走的是现有正式 mesh scene path，而不是新起的隐藏试验链。
- 阶段 6 结束后，当前 worktree 只保留这 4 个代码文件改动，说明本阶段扩展点已经收敛在计划内的正式主干 seam 上。
