# 20260417_160906_stage3_mesh_metal_pipeline_and_depth_path

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 3：建立 Mesh Metal 管线与 Depth 路径”实施后，本轮工作区里的实际代码改动。
- 文件名前缀时间戳 `20260417_160906` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 当前工作区还存在阶段 1 / 阶段 2 的未提交 changes；为避免不同阶段混在一起，本记录只覆盖这次阶段 3 实际改到的路径：`GameEngine_Ver_2/Runtime/Rendering/Metal/*`、`GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`、`GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`、`GameEngine_Ver_2/Shaders/Mesh.metal`、`Tools/AssetPipeline/generate_runtime_mesh_assets.sh`。
- 本阶段完成的是“正式 mesh Metal scene path + depth buffer + 单一主 pass 贯通 + iOS 构建脚本修正”。本阶段还没有进入阶段 4 的平台装配切换，也还没有把 `TriangleDemoEngine` 换成 `CarPreviewEngine`。

## 当前改动概览

```bash
# 文件路径: 工作区状态（仅阶段 3 相关路径）
# 函数/命令: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Shaders/Mesh.metal" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh"
# 功能说明: 下面是生成本记录前，与阶段 3 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
 M Tools/AssetPipeline/generate_runtime_mesh_assets.sh
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
?? GameEngine_Ver_2/Shaders/Mesh.metal
```

```bash
# 文件路径: 已跟踪文件差异统计（仅阶段 3 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/Metal" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Shaders/Mesh.metal" "Tools/AssetPipeline/generate_runtime_mesh_assets.sh"
# 功能说明: `MeshAssetStore.swift`、`MeshPipeline.swift`、`Mesh.metal` 是当前未跟踪新文件，所以不在下面这段 `git diff --stat` 统计内。
 GameEngine_Ver_2/Platform/iOS/iOSGameView.swift    |  5 +-
 .../Platform/macOS/macOSGameView.swift             |  5 +-
 .../Rendering/Metal/CombinedMetalFrameDrawer.swift | 95 +++++++++++++++++++++-
 .../Metal/MetalCompositionContracts.swift          |  1 +
 .../Runtime/Rendering/Metal/MetalContext.swift     |  4 +-
 .../Rendering/Metal/SceneMetalRenderer.swift       | 90 +++++++++++++++++---
 .../Runtime/Rendering/Metal/TrianglePipeline.swift | 27 +++++-
 .../Metal/VirtualControlsMetalPipeline.swift       | 51 ++++++++++--
 .../Metal/VirtualControlsMetalRenderer.swift       |  1 +
 .../AssetPipeline/generate_runtime_mesh_assets.sh  |  2 +
 10 files changed, 251 insertions(+), 30 deletions(-)
```

## 1. 新增 `MeshAssetStore.swift`：把运行时 mesh 资产转成 renderer 持有的 GPU 资源

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；`SceneMetalRenderer` 还没有正式的 GPU mesh 资源缓存层，无法把 `MeshRuntimeAsset` 转成可复用的 vertex/index buffer。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshAssetStore.swift
// 函数/作用域: final class MeshAssetStore / func prepareAsset(id:) / func asset(for:) / private func makeGPUAsset(...)
// 修改后功能: 新增 renderer-owned mesh GPU 资源缓存层，从 `MeshAssetCatalog` 读取 `MeshRuntimeAsset`，构建 vertex/index buffer 和 submesh 默认材质色，并按 assetID 缓存。
import Foundation
import Metal
import simd

private struct MeshGPUVertex {
    var position: SIMD4<Float>
    var normal: SIMD4<Float>
}

@MainActor
final class MeshAssetStore {
    struct GPUSubmesh {
        var id: String
        var objectID: String
        var indexCount: Int
        var indexBufferOffset: Int
        var baseColor: SIMD4<Float>
    }

    struct GPUAsset {
        var assetID: RenderMeshAssetID
        var bounds: MeshBounds
        var vertexBuffer: MTLBuffer
        var indexBuffer: MTLBuffer
        var submeshes: [GPUSubmesh]
    }

    private let device: MTLDevice
    private let assetCatalogResult: Result<MeshAssetCatalog, Error>
    private var cachedAssets: [RenderMeshAssetID: GPUAsset] = [:]
    private var failedAssetIDs: Set<RenderMeshAssetID> = []
    private var hasLoggedCatalogFailure = false

    init(
        device: MTLDevice,
        assetCatalogResult: Result<MeshAssetCatalog, Error>
    ) {
        self.device = device
        self.assetCatalogResult = assetCatalogResult
    }

    func prepareAsset(id assetID: RenderMeshAssetID) {
        _ = loadAssetIfNeeded(id: assetID)
    }

    func asset(for assetID: RenderMeshAssetID) -> GPUAsset? {
        loadAssetIfNeeded(id: assetID)
    }

    private func makeGPUAsset(
        from runtimeAsset: MeshRuntimeAsset,
        assetID: RenderMeshAssetID
    ) -> GPUAsset? {
        let gpuVertices = runtimeAsset.vertices.map { vertex in
            let normal = Self.normalizedNormal(from: vertex.normal)
            return MeshGPUVertex(
                position: SIMD4(vertex.position.x, vertex.position.y, vertex.position.z, 1),
                normal: SIMD4(normal.x, normal.y, normal.z, 0)
            )
        }

        guard let vertexBuffer = makeVertexBuffer(vertices: gpuVertices, assetID: assetID),
              let indexBuffer = makeIndexBuffer(indices: runtimeAsset.indices, assetID: assetID) else {
            return nil
        }

        var baseColorsByMaterialID: [String: SIMD4<Float>] = [:]
        for materialSlot in runtimeAsset.materialSlots {
            baseColorsByMaterialID[materialSlot.id] = Self.simdColor(from: materialSlot.fallbackBaseColor)
        }

        let submeshes = runtimeAsset.submeshes.compactMap { submesh -> GPUSubmesh? in
            guard submesh.indexCount > 0 else {
                return nil
            }

            return GPUSubmesh(
                id: submesh.id,
                objectID: submesh.objectID,
                indexCount: submesh.indexCount,
                indexBufferOffset: submesh.indexOffset * MemoryLayout<UInt32>.stride,
                baseColor: baseColorsByMaterialID[submesh.materialSlotID] ?? Self.simdColor(from: .neutralGray)
            )
        }

        return GPUAsset(
            assetID: assetID,
            bounds: runtimeAsset.bounds,
            vertexBuffer: vertexBuffer,
            indexBuffer: indexBuffer,
            submeshes: submeshes
        )
    }
}
```

变更说明：

- 这一步把“bundle 里的 JSON mesh 资产”正式落到了 renderer 侧的 GPU buffer 缓存层，不再需要在 `SceneMetalRenderer` 里临时拼装原始数组。
- 当前实现先做同步加载 + 按 `assetID` 缓存，但注释和结构已经把后续异步加载、LOD、常驻性管理、多车型共用资源的扩展点留好了。
- 默认材质色直接取 `MeshRuntimeAsset.materialSlots[].fallbackBaseColor`，对应阶段 1 的 `.mtl` 缺失兜底语义，没有让可见性依赖 authoring 材质文件。

## 2. 新增 `MeshPipeline.swift` + `Mesh.metal`：建立正式的 indexed mesh draw / MVP / depth / 默认光照

### 2.1 `MeshPipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；项目里还没有正式的 mesh Metal 管线，scene path 也还不能基于 camera + meshInstances 做 indexed draw。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: final class MeshPipeline / func encode(...) / private func projectionMatrix(...) / private static func makeDepthStencilState(device:)
// 修改后功能: 新增正式 mesh pipeline，负责按实例计算 clipFromModel / 法线矩阵、遍历 submesh 做 index draw，并启用 depth test。
import CoreGraphics
import Metal
import simd

private struct MeshFrameUniforms {
    var clipFromModel: simd_float4x4
    var worldNormalFromModel: simd_float3x3
    var padding: SIMD3<Float> = .zero
}

private struct MeshMaterialUniforms {
    var baseColor: SIMD4<Float>
}

@MainActor
final class MeshPipeline {
    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private let depthStencilState: MTLDepthStencilState

    func encode(
        meshAsset: MeshAssetStore.GPUAsset,
        meshInstance: RenderMeshInstance,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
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
            encoder.setVertexBytes(baseAddress, length: uniformBytes.count, index: 1)
        }

        for submesh in meshAsset.submeshes where !hiddenSubmeshIDs.contains(submesh.id) {
            var materialUniforms = MeshMaterialUniforms(baseColor: submesh.baseColor)
            withUnsafeBytes(of: &materialUniforms) { uniformBytes in
                encoder.setFragmentBytes(baseAddress, length: uniformBytes.count, index: 0)
            }

            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: submesh.indexCount,
                indexType: .uint32,
                indexBuffer: meshAsset.indexBuffer,
                indexBufferOffset: submesh.indexBufferOffset
            )
        }
    }

    private func projectionMatrix(
        for camera: RenderCamera3D,
        aspect: Float
    ) -> simd_float4x4 {
        // 这里把 snapshot camera 转成稳定的透视投影矩阵；
        // 后续赛车引擎即使升级到跟车镜头 / 回放镜头，仍复用这条 camera -> GPU uniform 主链。
        ...
    }

    private static func makeDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "MeshPipeline.Depth"
        descriptor.depthCompareFunction = .less
        descriptor.isDepthWriteEnabled = true
        return device.makeDepthStencilState(descriptor: descriptor)
    }
}
```

### 2.2 `Mesh.metal`

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/Mesh.metal
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；默认 Metal library 里还没有正式 mesh scene 的 vertex / fragment shader。
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/Mesh.metal
// 函数/作用域: vertex meshVertexMain / fragment meshFragmentMain
// 修改后功能: 新增 mesh scene shader，接收 `clipFromModel`、法线矩阵和基础材质色，输出最小可用的默认光照结果。
#include <metal_stdlib>

using namespace metal;

struct MeshVertex {
    float4 position;
    float4 normal;
};

struct MeshFrameUniforms {
    float4x4 clipFromModel;
    float3x3 worldNormalFromModel;
    float3 padding;
};

struct MeshMaterialUniforms {
    float4 baseColor;
};

struct MeshRasterizerData {
    float4 position [[position]];
    float3 normalWorld;
};

vertex MeshRasterizerData meshVertexMain(
    constant MeshVertex *vertices [[buffer(0)]],
    constant MeshFrameUniforms& frameUniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    MeshRasterizerData out;
    MeshVertex meshVertex = vertices[vertexID];
    out.position = frameUniforms.clipFromModel * float4(meshVertex.position.xyz, 1.0);
    out.normalWorld = normalize(frameUniforms.worldNormalFromModel * meshVertex.normal.xyz);
    return out;
}

fragment float4 meshFragmentMain(
    MeshRasterizerData in [[stage_in]],
    constant MeshMaterialUniforms& materialUniforms [[buffer(0)]]
) {
    float3 normalWorld = normalize(in.normalWorld);
    float3 lightDirectionWorld = normalize(float3(0.35, 1.0, 0.45));
    float diffuse = max(dot(normalWorld, lightDirectionWorld), 0.0);
    float lighting = 0.26 + diffuse * 0.74;
    return float4(materialUniforms.baseColor.rgb * lighting, materialUniforms.baseColor.a);
}
```

变更说明：

- `MeshPipeline.swift` 负责 CPU 侧相机 / 变换 / draw 调度，`Mesh.metal` 负责 GPU 侧 position + normal + baseColor 的最小可用着色；两者职责切开后，后续增加材质、阴影、实例化和更多 pass 会更顺。
- 当前光照故意保持最小实现，只解决“正式 3D 管线 + depth + 默认可见材质”的阶段 3 目标，没有提前引入完整材质系统。

## 3. `SceneMetalRenderer.swift`：从 triangle-only 编码升级为 mesh-first scene path，并保留 fallback

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: final class SceneMetalRenderer / func encodePendingFrame(matching:into:)
// 修改前功能: renderer 仍只持有 `TrianglePipeline`，`encodePendingFrame` 只消费 `renderFrameSnapshot?.triangle`。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private var pendingFrame: PendingSceneMetalFrame?

    init?(device: MTLDevice) {
        guard let trianglePipeline = TrianglePipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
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

        encoder.setViewport(metalViewport)
        encoder.setScissorRect(scissorRect)
        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            into: encoder
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: init?(device:) / func renderFrame(_:) / func encodePendingFrame(matching:into:) / private func encodeMeshScene(...)
// 修改后功能: renderer 改为优先消费 `camera + meshInstances` 的正式 mesh scene，并通过 `MeshAssetStore` 查询 GPU 资源；阶段 4 前保留 triangle fallback。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let meshAssetStore: MeshAssetStore
    private var pendingFrame: PendingSceneMetalFrame?

    init?(device: MTLDevice) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        let assetCatalogResult: Result<MeshAssetCatalog, Error> = Result { try MeshAssetCatalog() }
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        pendingFrame = PendingSceneMetalFrame(
            frameIndex: context.frameIndex,
            renderFrameSnapshot: context.renderFrameSnapshot
        )

        // 在真正编码前预热资源查询，避免第一次进入 mesh scene 时再做临时 lookup。
        if let renderFrameSnapshot = context.renderFrameSnapshot {
            prepareAssets(for: renderFrameSnapshot)
        }
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
              let sceneViewport = sceneViewport(in: envelope.viewportLayout),
              let clippedViewportRect = clippedViewportRect(
                  rectPxTopLeft: sceneViewport.rectPxTopLeft,
                  drawablePixelSize: envelope.drawablePixelSize
              ),
              let metalViewport = metalViewport(for: clippedViewportRect),
              let scissorRect = scissorRect(for: clippedViewportRect) else {
            return
        }

        encoder.setViewport(metalViewport)
        encoder.setScissorRect(scissorRect)

        if let renderFrameSnapshot = pendingFrame.renderFrameSnapshot,
           let camera = renderFrameSnapshot.camera,
           !renderFrameSnapshot.meshInstances.isEmpty {
            encodeMeshScene(
                renderFrameSnapshot: renderFrameSnapshot,
                camera: camera,
                viewportRectPxTopLeft: clippedViewportRect,
                colorPixelFormat: envelope.colorPixelFormat,
                depthStencilPixelFormat: envelope.depthStencilPixelFormat,
                into: encoder
            )
            return
        }

        guard let triangle = pendingFrame.renderFrameSnapshot?.triangle else {
            return
        }

        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeMeshScene(
        renderFrameSnapshot: RenderFrameSnapshot,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        for meshInstance in renderFrameSnapshot.meshInstances {
            guard let meshAsset = meshAssetStore.asset(for: meshInstance.assetID) else {
                continue
            }

            meshPipeline.encode(
                meshAsset: meshAsset,
                meshInstance: meshInstance,
                camera: camera,
                viewportRectPxTopLeft: viewportRectPxTopLeft,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }
}
```

变更说明：

- 这一步把阶段 2 的 `camera + meshInstances` 契约真正接到了 Metal scene path 上，不再只是“快照结构已经定义好，但 renderer 还没消费”。
- 同时保留 `triangle` fallback，是为了阶段 3 完成后仍能编译并暂时兼容当前平台装配路径；真正把主路径切到 `CarPreviewEngine` 是阶段 4。

## 4. `CombinedMetalFrameDrawer.swift` + `MetalContext.swift` + `MetalCompositionContracts.swift`：在单一 present 架构里补 depth attachment

### 4.1 `MetalContext.swift` + `MetalCompositionContracts.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: struct MetalRenderTarget / struct CombinedMetalFrameEnvelope
// 修改前功能: 主 render target 和组合帧 envelope 只透传颜色格式，没有 depthStencilPixelFormat。
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
}

struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: struct MetalRenderTarget / struct CombinedMetalFrameEnvelope
// 修改后功能: 为 host-owned main pass 增加 depthStencilPixelFormat 透传，让 scene / overlay 共用同一个带 depth 的主 pass。
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
    var depthStencilPixelFormat: MTLPixelFormat
}

struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
    var depthStencilPixelFormat: MTLPixelFormat
}
```

### 4.2 `CombinedMetalFrameDrawer.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: func drawPendingFrame(to:)
// 修改前功能: drawer 只配置 color clear，然后直接建立 encoder；主 pass 里没有 depth attachment，也没有 depth texture 复用逻辑。
func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    ...
    colorAttachment.loadAction = .clear
    colorAttachment.storeAction = .store
    colorAttachment.clearColor = MTLClearColor(
        red: clearColor.red,
        green: clearColor.green,
        blue: clearColor.blue,
        alpha: clearColor.alpha
    )

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
        return
    }

    let envelope = CombinedMetalFrameEnvelope(
        frameIndex: pendingFrame.frameIndex,
        presentation: pendingFrame.presentation,
        viewportLayout: pendingFrame.viewportLayout,
        drawablePixelSize: drawablePixelSize,
        colorPixelFormat: renderTarget.colorPixelFormat
    )
    ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: func drawPendingFrame(to:) / private func configureDepthAttachment(...) / private func makeOrReuseDepthTexture(...)
// 修改后功能: 在唯一主 render pass 中补上 depth clear / depth attachment，并按尺寸和像素格式缓存 depth texture，仍保持单 command buffer + 单次 present。
final class CombinedMetalFrameDrawer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private struct CachedDepthAttachment {
        var texture: MTLTexture
        var width: Int
        var height: Int
        var pixelFormat: MTLPixelFormat
    }

    private var cachedDepthAttachment: CachedDepthAttachment?

    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        ...
        colorAttachment.loadAction = .clear
        colorAttachment.storeAction = .store
        colorAttachment.clearColor = MTLClearColor(
            red: clearColor.red,
            green: clearColor.green,
            blue: clearColor.blue,
            alpha: clearColor.alpha
        )

        guard configureDepthAttachment(
            on: renderPassDescriptor,
            renderTarget: renderTarget,
            drawablePixelSize: drawablePixelSize
        ) else {
            return
        }

        let envelope = CombinedMetalFrameEnvelope(
            frameIndex: pendingFrame.frameIndex,
            presentation: pendingFrame.presentation,
            viewportLayout: pendingFrame.viewportLayout,
            drawablePixelSize: drawablePixelSize,
            colorPixelFormat: renderTarget.colorPixelFormat,
            depthStencilPixelFormat: renderTarget.depthStencilPixelFormat
        )
        ...
    }

    private func configureDepthAttachment(
        on renderPassDescriptor: MTLRenderPassDescriptor,
        renderTarget: MetalRenderTarget,
        drawablePixelSize: CGSize
    ) -> Bool {
        let depthStencilPixelFormat = renderTarget.depthStencilPixelFormat
        guard depthStencilPixelFormat != .invalid else {
            renderPassDescriptor.depthAttachment.texture = nil
            return true
        }

        if renderPassDescriptor.depthAttachment.texture == nil {
            guard let depthTexture = makeOrReuseDepthTexture(
                width: width,
                height: height,
                pixelFormat: depthStencilPixelFormat
            ) else {
                return false
            }
            renderPassDescriptor.depthAttachment.texture = depthTexture
        }

        renderPassDescriptor.depthAttachment.loadAction = .clear
        renderPassDescriptor.depthAttachment.storeAction = .dontCare
        renderPassDescriptor.depthAttachment.clearDepth = 1
        return true
    }
}
```

变更说明：

- 阶段 3 最关键的边界之一，就是 depth 也必须留在 `CombinedMetalFrameDrawer` 这条 host-owned 主提交通道里，而不是让 `SceneMetalRenderer` 自己搞第二套 render pass / command buffer。
- 这里的 depth texture 复用是 renderer 内部实现细节，外部 runtime / engine / host view 仍然只看到统一的 draw 调度和单次 present。

## 5. `TrianglePipeline.swift` + `VirtualControlsMetalPipeline.swift` + `VirtualControlsMetalRenderer.swift`：让旧路径兼容同一个带 depth 的主 pass

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: func TrianglePipeline.encode(...) / func VirtualControlsMetalPipeline.encode(...) / func VirtualControlsMetalRenderer.encodePendingFrame(...)
// 修改前功能: 旧 pipeline 只接收 colorPixelFormat，没有 depth pixel format，overlay / triangle path 也没有显式重置 depth state。
trianglePipeline.encode(
    triangle: triangle,
    viewportRectPxTopLeft: clippedViewportRect,
    colorPixelFormat: envelope.colorPixelFormat,
    into: encoder
)

virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: envelope.presentation,
    colorPixelFormat: envelope.colorPixelFormat,
    into: encoder
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift + GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: func TrianglePipeline.encode(...) / func VirtualControlsMetalPipeline.encode(...) / func VirtualControlsMetalRenderer.encodePendingFrame(...)
// 修改后功能: 旧路径也接入 depthStencilPixelFormat，使其能继续共享带 depth 的主 pass；同时显式设 `setDepthStencilState(nil)`，避免被前面的 scene depth 状态污染。
trianglePipeline.encode(
    triangle: triangle,
    viewportRectPxTopLeft: clippedViewportRect,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)

encoder.setRenderPipelineState(pipelineState)
encoder.setDepthStencilState(nil)

virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: envelope.presentation,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)

encoder.setViewport(viewport)
encoder.setScissorRect(scissorRect)
encoder.setDepthStencilState(nil)
```

变更说明：

- 这是阶段 3 里一个容易漏掉但必须做的兼容修正：一旦主 pass 有了 depth attachment，同一 pass 里的老 pipeline state 也必须匹配对应的 depth pixel format。
- 另外显式 `setDepthStencilState(nil)` 是为了保证虚拟手柄 / triangle fallback 不会意外吃到前一段 mesh scene 的 depth test 配置。

## 6. `macOSGameView.swift` + `iOSGameView.swift`：让 host view 真正提供 depth surface

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift + GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
// 函数/作用域: private func configureMetalSurface() / private func makeCurrentRenderTarget(for:)
// 修改前功能: host view 只配置颜色缓冲，并且传给 drawer 的 `MetalRenderTarget` 只有 colorPixelFormat。
private func configureMetalSurface() {
    delegate = self
    framebufferOnly = true
    autoResizeDrawable = true
    enableSetNeedsDisplay = true
    isPaused = true
    colorPixelFormat = .bgra8Unorm_srgb
}

private func makeCurrentRenderTarget(for view: MTKView) -> MetalRenderTarget? {
    ...
    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift + GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
// 函数/作用域: private func configureMetalSurface() / private func makeCurrentRenderTarget(for:)
// 修改后功能: host view 补齐 `depthStencilPixelFormat = .depth32Float` 和 `clearDepth = 1`，并把 depth pixel format 一起交给 drawer。
private func configureMetalSurface() {
    delegate = self
    framebufferOnly = true
    autoResizeDrawable = true
    enableSetNeedsDisplay = true
    isPaused = true
    colorPixelFormat = .bgra8Unorm_srgb
    depthStencilPixelFormat = .depth32Float
    clearDepth = 1
}

private func makeCurrentRenderTarget(for view: MTKView) -> MetalRenderTarget? {
    ...
    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat
    )
}
```

变更说明：

- 这一步把 depth 从“renderer 想用”变成了“host surface 真正提供”。没有这一步，前面的 depth attachment 逻辑只是内部空转，无法跟 MTKView 主 surface 对齐。
- macOS 和 iOS 两个 host view 都一起补了，是为了让共享 scene path 在两个平台上保持同一套 contract。

## 7. `generate_runtime_mesh_assets.sh`：为 iOS 构建验证补上宿主机 SDK 固定化

修改前：

```bash
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/命令: swiftc 调用段
# 修改前功能: 构建期 OBJ 导入器直接调用 `swiftc`，会继承当前 build 的平台 SDK；在 iPhoneOS 构建中，这会把“宿主机工具编译”错误地带进 iOS SDK 环境。
PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
SWIFTC_BIN="${TOOLCHAIN_DIR:-}/usr/bin/swiftc"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

"$SWIFTC_BIN" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift" \
    -o "$IMPORTER_BIN"
```

修改后：

```bash
# 文件路径: Tools/AssetPipeline/generate_runtime_mesh_assets.sh
# 函数/命令: swiftc 调用段
# 修改后功能: 明确把构建期导入器固定到 macOS SDK 编译，确保它始终作为“宿主机运行的工具”构建，而不是被当前 app 目标平台带偏。
PROJECT_ROOT="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
SWIFTC_BIN="${TOOLCHAIN_DIR:-}/usr/bin/swiftc"
HOST_SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
IMPORTER_BIN="$(mktemp "${TMPDIR:-/tmp}/obj-mesh-importer.XXXXXX")"

"$SWIFTC_BIN" \
    -sdk "$HOST_SDKROOT" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshRuntimeAsset.swift" \
    "$PROJECT_ROOT/GameEngine_Ver_2/Runtime/Assets/MeshAssetManifest.swift" \
    "$PROJECT_ROOT/Tools/AssetPipeline/ObjMeshImporter.swift" \
    -o "$IMPORTER_BIN"
```

变更说明：

- 这不是阶段 3 计划正文里最初列出的主改造点，但它确实是“刚刚这轮修改”里实际发生的修正。
- 触发原因是：阶段 3 完成后跑 iOS 构建验证时，构建期 OBJ 导入器仍被错误地放进 iPhoneOS 环境编译，导致验证被脚本问题卡住。修完后，iOS build 才真正通过。

## 8. 本轮没有发生的改动

- 本轮没有修改 `RenderFrameSnapshot.swift` 或 `CarPreviewEngine.swift`；阶段 2 已经把 scene contract 和预览 engine 建好，阶段 3 的工作重点是 renderer / Metal / host surface。
- 本轮没有修改 `macOSViewController.swift`、`iOSViewController.swift` 这些平台装配层，也没有把 `TriangleDemoEngine` 切到 `CarPreviewEngine`；这仍然属于阶段 4。
- 本轮没有引入完整材质系统、纹理采样、阴影 pass、赛道几何或多车同屏调度；当前只建立了第一条正式 mesh scene pipeline。

## 验证结论

```bash
# 文件路径: Lint 验证
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮阶段 3 修改文件是否引入新的 IDE 诊断。
No linter errors found.
```

```bash
# 文件路径: 构建验证（macOS）
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 验证阶段 3 的 mesh pipeline / depth path / host view 改造在 macOS 目标上可编译通过。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 构建验证（iOS）
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 功能说明: 在补完宿主机 SDK 脚本修正后，验证共享 scene path 和 iOS host view 路径也能编译通过。
** BUILD SUCCEEDED **
```
