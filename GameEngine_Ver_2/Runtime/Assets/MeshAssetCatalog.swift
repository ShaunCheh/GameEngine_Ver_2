import Foundation

enum MeshAssetCatalogError: LocalizedError {
    case manifestNotFound
    case manifestDecodingFailed(Error)
    case assetNotFound(String)
    case assetResourceNotFound(assetID: String, resourceName: String, resourceExtension: String)
    case assetDecodingFailed(assetID: String, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .manifestNotFound:
            return "Mesh asset manifest was not found in the app bundle."
        case .manifestDecodingFailed(let error):
            return "Mesh asset manifest failed to decode: \(error)"
        case .assetNotFound(let assetID):
            return "Mesh asset '\(assetID)' is not declared in the manifest."
        case let .assetResourceNotFound(assetID, resourceName, resourceExtension):
            return "Mesh asset resource for '\(assetID)' was not found: \(resourceName).\(resourceExtension)"
        case let .assetDecodingFailed(assetID, error):
            return "Mesh asset '\(assetID)' failed to decode: \(error)"
        }
    }
}

/// Resolves build-generated mesh assets from the app bundle. Stage 1 only needs
/// lookup and decode, but the catalog intentionally becomes the future seam for
/// async loading, cache ownership, and multi-asset expansion.
struct MeshAssetCatalog {
    private enum Resource {
        static let manifestBasename = "mesh_manifest"
        static let manifestExtension = "json"
        static let preferredSubdirectory = "Assets/RuntimeMeshes"
    }

    let bundle: Bundle
    let manifest: MeshAssetManifest

    init(bundle: Bundle = .main) throws {
        self.bundle = bundle
        self.manifest = try MeshAssetCatalog.loadManifest(from: bundle)
    }

    func loadAsset(id assetID: String) throws -> MeshRuntimeAsset {
        guard let entry = manifest.entry(id: assetID) else {
            throw MeshAssetCatalogError.assetNotFound(assetID)
        }

        guard let assetURL = assetURL(for: entry, in: bundle) else {
            throw MeshAssetCatalogError.assetResourceNotFound(
                assetID: assetID,
                resourceName: entry.resourceBasename,
                resourceExtension: entry.resourceExtension
            )
        }

        do {
            let data = try Data(contentsOf: assetURL)
            return try JSONDecoder().decode(MeshRuntimeAsset.self, from: data)
        } catch {
            throw MeshAssetCatalogError.assetDecodingFailed(assetID: assetID, underlying: error)
        }
    }

    static func loadManifest(from bundle: Bundle) throws -> MeshAssetManifest {
        guard let manifestURL = manifestURL(in: bundle) else {
            throw MeshAssetCatalogError.manifestNotFound
        }

        do {
            let data = try Data(contentsOf: manifestURL)
            return try JSONDecoder().decode(MeshAssetManifest.self, from: data)
        } catch {
            throw MeshAssetCatalogError.manifestDecodingFailed(error)
        }
    }

    private static func manifestURL(in bundle: Bundle) -> URL? {
        if let preferred = bundle.url(
            forResource: Resource.manifestBasename,
            withExtension: Resource.manifestExtension,
            subdirectory: Resource.preferredSubdirectory
        ) {
            return preferred
        }

        if let flattened = bundle.url(
            forResource: Resource.manifestBasename,
            withExtension: Resource.manifestExtension
        ) {
            return flattened
        }

        return bundle
            .urls(forResourcesWithExtension: Resource.manifestExtension, subdirectory: nil)?
            .first(where: { $0.lastPathComponent == "\(Resource.manifestBasename).\(Resource.manifestExtension)" })
    }

    private func assetURL(for entry: MeshAssetManifestEntry, in bundle: Bundle) -> URL? {
        let directLookup = bundle.url(
            forResource: entry.resourceBasename,
            withExtension: entry.resourceExtension,
            subdirectory: entry.preferredSubdirectory
        )
        if let directLookup {
            return directLookup
        }

        let flattenedLookup = bundle.url(
            forResource: entry.resourceBasename,
            withExtension: entry.resourceExtension
        )
        if let flattenedLookup {
            return flattenedLookup
        }

        let expectedFilename = "\(entry.resourceBasename).\(entry.resourceExtension)"
        return bundle
            .urls(forResourcesWithExtension: entry.resourceExtension, subdirectory: nil)?
            .first(where: { $0.lastPathComponent == expectedFilename })
    }
}
