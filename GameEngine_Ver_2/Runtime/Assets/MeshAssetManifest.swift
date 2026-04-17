import Foundation

/// Manifest entry point for bundle-shipped runtime mesh assets. The manifest is
/// the stable lookup seam that later stages can keep using even when the asset
/// catalog expands from one preview car to multiple vehicles, tracks, and
/// streamed environment meshes.
struct MeshAssetManifestEntry: Codable, Equatable {
    var assetID: String
    var displayName: String
    var sourceRelativePath: String
    var resourceBasename: String
    var resourceExtension: String
    var preferredSubdirectory: String?
    var objectIDs: [String]
    var bounds: MeshBounds
}

struct MeshAssetManifest: Codable, Equatable {
    var formatVersion: Int = 1
    var generatedBy: String
    var generatedAt: String
    var meshes: [MeshAssetManifestEntry]

    func entry(id assetID: String) -> MeshAssetManifestEntry? {
        meshes.first(where: { $0.assetID == assetID })
    }
}
