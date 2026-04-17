import Foundation
import Metal
import simd

private struct MeshGPUVertex {
    var position: SIMD4<Float>
    var normal: SIMD4<Float>
}

@MainActor
/// Owns the renderer-side GPU translation of build-generated mesh assets.
/// Scene code keeps publishing only asset IDs in `RenderFrameSnapshot`; this
/// store is the seam that can later grow into async loading, LOD selection,
/// residency tracking, and multi-vehicle cache management without teaching the
/// engine or host view about Metal buffers.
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
        var objectPivotsByID: [String: SIMD3<Float>]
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

    private func loadAssetIfNeeded(id assetID: RenderMeshAssetID) -> GPUAsset? {
        if let cachedAsset = cachedAssets[assetID] {
            return cachedAsset
        }

        guard !failedAssetIDs.contains(assetID) else {
            return nil
        }

        guard case .success(let assetCatalog) = assetCatalogResult else {
            logCatalogFailureOnce()
            failedAssetIDs.insert(assetID)
            return nil
        }

        do {
            let runtimeAsset = try assetCatalog.loadAsset(id: assetID.rawValue)
            guard let gpuAsset = makeGPUAsset(from: runtimeAsset, assetID: assetID) else {
                failedAssetIDs.insert(assetID)
                return nil
            }

            cachedAssets[assetID] = gpuAsset
            logAssetLoaded(gpuAsset)
            return gpuAsset
        } catch {
            failedAssetIDs.insert(assetID)
            NSLog("[MeshAssetStore] kind=assetLoadFailed assetID=%@ error=%@", assetID.rawValue, String(describing: error))
            return nil
        }
    }

    private func makeGPUAsset(
        from runtimeAsset: MeshRuntimeAsset,
        assetID: RenderMeshAssetID
    ) -> GPUAsset? {
        guard !runtimeAsset.vertices.isEmpty,
              !runtimeAsset.indices.isEmpty else {
            NSLog("[MeshAssetStore] kind=emptyRuntimeAsset assetID=%@", assetID.rawValue)
            return nil
        }

        let gpuVertices = runtimeAsset.vertices.map { vertex in
            let normal = Self.normalizedNormal(from: vertex.normal)
            return MeshGPUVertex(
                position: SIMD4(
                    vertex.position.x,
                    vertex.position.y,
                    vertex.position.z,
                    1
                ),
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

        guard !submeshes.isEmpty else {
            NSLog("[MeshAssetStore] kind=noDrawableSubmeshes assetID=%@", assetID.rawValue)
            return nil
        }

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

    private func makeVertexBuffer(
        vertices: [MeshGPUVertex],
        assetID: RenderMeshAssetID
    ) -> MTLBuffer? {
        let bufferLength = vertices.count * MemoryLayout<MeshGPUVertex>.stride
        guard bufferLength > 0 else {
            return nil
        }

        let buffer = vertices.withUnsafeBytes { rawBuffer -> MTLBuffer? in
            guard let baseAddress = rawBuffer.baseAddress else {
                return nil
            }

            return device.makeBuffer(
                bytes: baseAddress,
                length: rawBuffer.count,
                options: []
            )
        }

        guard let buffer else {
            NSLog("[MeshAssetStore] kind=vertexBufferCreationFailed assetID=%@", assetID.rawValue)
            return nil
        }

        buffer.label = "MeshAssetStore.VertexBuffer.\(assetID.rawValue)"
        return buffer
    }

    private func makeIndexBuffer(
        indices: [UInt32],
        assetID: RenderMeshAssetID
    ) -> MTLBuffer? {
        let bufferLength = indices.count * MemoryLayout<UInt32>.stride
        guard bufferLength > 0 else {
            return nil
        }

        let buffer = indices.withUnsafeBytes { rawBuffer -> MTLBuffer? in
            guard let baseAddress = rawBuffer.baseAddress else {
                return nil
            }

            return device.makeBuffer(
                bytes: baseAddress,
                length: rawBuffer.count,
                options: []
            )
        }

        guard let buffer else {
            NSLog("[MeshAssetStore] kind=indexBufferCreationFailed assetID=%@", assetID.rawValue)
            return nil
        }

        buffer.label = "MeshAssetStore.IndexBuffer.\(assetID.rawValue)"
        return buffer
    }

    private func logCatalogFailureOnce() {
        guard !hasLoggedCatalogFailure else {
            return
        }
        hasLoggedCatalogFailure = true

        if case .failure(let error) = assetCatalogResult {
            NSLog("[MeshAssetStore] kind=assetCatalogUnavailable error=%@", String(describing: error))
        }
    }

    private func logAssetLoaded(_ asset: GPUAsset) {
        NSLog(
            "[MeshAssetStore] kind=assetLoaded assetID=%@ submeshCount=%ld vertexBytes=%ld indexBytes=%ld",
            asset.assetID.rawValue,
            asset.submeshes.count,
            asset.vertexBuffer.length,
            asset.indexBuffer.length
        )
    }

    private static func normalizedNormal(from normal: MeshFloat3) -> SIMD3<Float> {
        let vector = SIMD3(normal.x, normal.y, normal.z)
        let lengthSquared = simd_length_squared(vector)
        guard lengthSquared > 0.000_001 else {
            return SIMD3(0, 1, 0)
        }

        return simd_normalize(vector)
    }

    private static func simdColor(from color: MeshColorRGBA) -> SIMD4<Float> {
        SIMD4(color.red, color.green, color.blue, color.alpha)
    }
}
