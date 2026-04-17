import Foundation

/// Shared scalar payloads for runtime mesh assets. Stage 1 keeps them simple
/// and Codable so imported assets can live in bundle resources now, while later
/// stages can still evolve the storage backend without rewriting scene-facing
/// asset semantics.
struct MeshFloat2: Codable, Equatable {
    var x: Float
    var y: Float

    static let zero = MeshFloat2(x: 0, y: 0)
}

struct MeshFloat3: Codable, Equatable {
    var x: Float
    var y: Float
    var z: Float

    static let zero = MeshFloat3(x: 0, y: 0, z: 0)
}

struct MeshColorRGBA: Codable, Equatable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    static let neutralGray = MeshColorRGBA(red: 0.7, green: 0.7, blue: 0.7, alpha: 1)
}

struct MeshBounds: Codable, Equatable {
    var min: MeshFloat3
    var max: MeshFloat3
}

struct MeshRuntimeVertex: Codable, Equatable {
    var position: MeshFloat3
    var normal: MeshFloat3
    var uv: MeshFloat2
}

/// Captures the material slot contract the runtime can rely on before a full
/// material system exists. Missing `.mtl` data intentionally falls back to a
/// default slot so geometry visibility never depends on authored materials.
struct MeshRuntimeMaterialSlot: Codable, Equatable {
    var id: String
    var displayName: String
    var sourceMaterialName: String?
    var usesDefaultMaterial: Bool
    var fallbackBaseColor: MeshColorRGBA
    var fallbackReason: String?
}

struct MeshRuntimeSubmesh: Codable, Equatable {
    var id: String
    var displayName: String
    var objectID: String
    var materialSlotID: String
    var indexOffset: Int
    var indexCount: Int
    var triangleCount: Int
    var bounds: MeshBounds
}

struct MeshRuntimeObject: Codable, Equatable {
    var id: String
    var displayName: String
    var submeshIDs: [String]
    var bounds: MeshBounds
}

/// Versioned runtime mesh payload produced by the build-time asset pipeline.
/// Stage 1 focuses on static mesh data for `LowPolyCar1.obj`, but this type is
/// intentionally generic enough to keep serving future vehicles, track props,
/// and LOD-ready mesh variants without runtime OBJ parsing.
struct MeshRuntimeAsset: Codable, Equatable {
    var formatVersion: Int = 1
    var assetID: String
    var displayName: String
    var sourceRelativePath: String
    var sourceMaterialLibraryName: String?
    var generatedBy: String
    var generatedAt: String
    var vertices: [MeshRuntimeVertex]
    var indices: [UInt32]
    var materialSlots: [MeshRuntimeMaterialSlot]
    var submeshes: [MeshRuntimeSubmesh]
    var objects: [MeshRuntimeObject]
    var bounds: MeshBounds

    var vertexCount: Int {
        vertices.count
    }

    var triangleCount: Int {
        indices.count / 3
    }
}
