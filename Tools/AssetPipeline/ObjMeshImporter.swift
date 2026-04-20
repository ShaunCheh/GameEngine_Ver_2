import Foundation

enum ObjMeshImporterError: LocalizedError {
    case missingArgument(String)
    case unknownArgument(String)
    case invalidValue(String)
    case unreadableOBJ(URL)
    case invalidOBJ(line: Int, reason: String)
    case invalidRelativePath(URL)
    case invalidBounds
    case manifestDecodingFailed(URL, Error)

    var errorDescription: String? {
        switch self {
        case .missingArgument(let name):
            return "Missing required argument: \(name)"
        case .unknownArgument(let name):
            return "Unknown argument: \(name)"
        case .invalidValue(let message):
            return "Invalid importer value: \(message)"
        case .unreadableOBJ(let url):
            return "OBJ source file could not be read: \(url.path)"
        case let .invalidOBJ(line, reason):
            return "OBJ parse error at line \(line): \(reason)"
        case .invalidRelativePath(let url):
            return "Failed to derive a source-root-relative path for: \(url.path)"
        case .invalidBounds:
            return "Importer failed to compute valid mesh bounds."
        case let .manifestDecodingFailed(url, error):
            return "Failed to decode existing mesh manifest at \(url.path): \(error)"
        }
    }
}

private struct ImportOptions {
    var sourceRoot: URL
    var inputOBJ: URL
    var outputDirectory: URL
    var manifestURL: URL
    var assetID: String
    var displayName: String
    var bundleSubdirectory: String?
    var sourceRelativePathOverride: String?

    init(arguments: [String]) throws {
        var sourceRoot: URL?
        var inputOBJ: URL?
        var outputDirectory: URL?
        var manifestURL: URL?
        var assetID: String?
        var displayName: String?
        var bundleSubdirectory: String?
        var sourceRelativePathOverride: String?

        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--source-root":
                index += 1
                sourceRoot = URL(fileURLWithPath: try Self.value(after: argument, at: index, in: arguments))
            case "--input":
                index += 1
                inputOBJ = URL(fileURLWithPath: try Self.value(after: argument, at: index, in: arguments))
            case "--output-dir":
                index += 1
                outputDirectory = URL(fileURLWithPath: try Self.value(after: argument, at: index, in: arguments))
            case "--manifest":
                index += 1
                manifestURL = URL(fileURLWithPath: try Self.value(after: argument, at: index, in: arguments))
            case "--asset-id":
                index += 1
                assetID = try Self.value(after: argument, at: index, in: arguments)
            case "--display-name":
                index += 1
                displayName = try Self.value(after: argument, at: index, in: arguments)
            case "--bundle-subdirectory":
                index += 1
                bundleSubdirectory = try Self.value(after: argument, at: index, in: arguments)
            case "--source-relative-path":
                index += 1
                sourceRelativePathOverride = try Self.value(after: argument, at: index, in: arguments)
            default:
                throw ObjMeshImporterError.unknownArgument(argument)
            }
            index += 1
        }

        guard let sourceRoot else { throw ObjMeshImporterError.missingArgument("--source-root") }
        guard let inputOBJ else { throw ObjMeshImporterError.missingArgument("--input") }
        guard let outputDirectory else { throw ObjMeshImporterError.missingArgument("--output-dir") }
        guard let manifestURL else { throw ObjMeshImporterError.missingArgument("--manifest") }
        guard let assetID, !assetID.isEmpty else { throw ObjMeshImporterError.missingArgument("--asset-id") }
        guard let displayName, !displayName.isEmpty else { throw ObjMeshImporterError.missingArgument("--display-name") }

        self.sourceRoot = sourceRoot.standardizedFileURL
        self.inputOBJ = inputOBJ.standardizedFileURL
        self.outputDirectory = outputDirectory.standardizedFileURL
        self.manifestURL = manifestURL.standardizedFileURL
        self.assetID = assetID
        self.displayName = displayName
        self.bundleSubdirectory = bundleSubdirectory
        self.sourceRelativePathOverride = try Self.validatedSourceRelativePathOverride(sourceRelativePathOverride)
    }

    private static func value(after argument: String, at index: Int, in arguments: [String]) throws -> String {
        guard index < arguments.count else {
            throw ObjMeshImporterError.missingArgument(argument)
        }
        return arguments[index]
    }

    private static func validatedSourceRelativePathOverride(_ rawValue: String?) throws -> String? {
        guard let rawValue else {
            return nil
        }

        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ObjMeshImporterError.invalidValue("Source-relative path override must not be empty.")
        }
        guard !trimmed.hasPrefix("/") else {
            throw ObjMeshImporterError.invalidValue("Source-relative path override must remain relative to the source root.")
        }

        return trimmed
    }
}

private struct OBJIndexTriplet: Hashable {
    var position: Int
    var texcoord: Int?
    var normal: Int?
}

private struct BoundsAccumulator {
    private(set) var minX: Float?
    private(set) var minY: Float?
    private(set) var minZ: Float?
    private(set) var maxX: Float?
    private(set) var maxY: Float?
    private(set) var maxZ: Float?

    mutating func include(_ point: MeshFloat3) {
        minX = Swift.min(minX ?? point.x, point.x)
        minY = Swift.min(minY ?? point.y, point.y)
        minZ = Swift.min(minZ ?? point.z, point.z)
        maxX = Swift.max(maxX ?? point.x, point.x)
        maxY = Swift.max(maxY ?? point.y, point.y)
        maxZ = Swift.max(maxZ ?? point.z, point.z)
    }

    func finalize() throws -> MeshBounds {
        guard let minX,
              let minY,
              let minZ,
              let maxX,
              let maxY,
              let maxZ else {
            throw ObjMeshImporterError.invalidBounds
        }

        return MeshBounds(
            min: MeshFloat3(x: minX, y: minY, z: minZ),
            max: MeshFloat3(x: maxX, y: maxY, z: maxZ)
        )
    }
}

private struct MaterialSlotBuilder {
    var id: String
    var displayName: String
    var sourceMaterialName: String?
    var fallbackBaseColor: MeshColorRGBA
    var fallbackReason: String?
}

private struct SubmeshBuilder {
    var id: String
    var displayName: String
    var objectID: String
    var materialSlotID: String
    var indices: [UInt32] = []
    var bounds = BoundsAccumulator()
}

private struct ObjectBuilder {
    var id: String
    var displayName: String
    var submeshIDs: [String] = []
    var bounds = BoundsAccumulator()
}

private struct ImportResult {
    var asset: MeshRuntimeAsset
    var manifestEntry: MeshAssetManifestEntry
}

/// Build-time OBJ importer for the first racing asset pipeline milestone.
/// Stage 1 keeps the importer focused on static meshes, but the generated
/// format and manifest are intentionally versioned so later stages can extend
/// them to more vehicles, track props, and richer material systems.
private enum ObjMeshImporter {
    static func run(options: ImportOptions) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)

        let result = try importOBJ(
            from: options.inputOBJ,
            sourceRoot: options.sourceRoot,
            preferredBundleSubdirectory: options.bundleSubdirectory,
            assetID: options.assetID,
            displayName: options.displayName,
            sourceRelativePathOverride: options.sourceRelativePathOverride
        )

        let assetFilename = "\(options.assetID).meshasset.json"
        let assetURL = options.outputDirectory.appendingPathComponent(assetFilename)
        try writeAsset(result.asset, to: assetURL)
        try updateManifest(
            at: options.manifestURL,
            with: result.manifestEntry
        )
    }

    private static func importOBJ(
        from inputURL: URL,
        sourceRoot: URL,
        preferredBundleSubdirectory: String?,
        assetID: String,
        displayName: String,
        sourceRelativePathOverride: String?
    ) throws -> ImportResult {
        guard let fileContents = try? String(contentsOf: inputURL, encoding: .utf8) else {
            throw ObjMeshImporterError.unreadableOBJ(inputURL)
        }

        let inputDirectory = inputURL.deletingLastPathComponent()
        let sourceMaterialLibraryName = referencedMaterialLibrary(in: fileContents)
        let materialLibraryExists = sourceMaterialLibraryName.map {
            FileManager.default.fileExists(atPath: inputDirectory.appendingPathComponent($0).path)
        } ?? false

        var positions: [MeshFloat3] = []
        var texcoords: [MeshFloat2] = []
        var normals: [MeshFloat3] = []

        var currentObjectName = "default_object"
        var currentMaterialName: String?

        var materialSlotsByKey: [String: MaterialSlotBuilder] = [:]
        var materialSlotOrder: [String] = []
        var objectBuildersByID: [String: ObjectBuilder] = [:]
        var objectIDsByName: [String: String] = [:]
        var objectOrder: [String] = []
        var submeshBuildersByID: [String: SubmeshBuilder] = [:]
        var submeshOrder: [String] = []
        var usedVertexMap: [OBJIndexTriplet: UInt32] = [:]
        var vertices: [MeshRuntimeVertex] = []

        for (zeroBasedIndex, rawLine) in fileContents.components(separatedBy: .newlines).enumerated() {
            let lineNumber = zeroBasedIndex + 1
            guard let line = trimmedLine(from: rawLine) else {
                continue
            }

            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let keyword = parts.first else {
                continue
            }

            switch keyword {
            case "v":
                guard parts.count >= 4,
                      let x = Float(parts[1]),
                      let y = Float(parts[2]),
                      let z = Float(parts[3]) else {
                    throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "Invalid position record.")
                }
                positions.append(MeshFloat3(x: x, y: y, z: z))

            case "vt":
                guard parts.count >= 3,
                      let u = Float(parts[1]),
                      let v = Float(parts[2]) else {
                    throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "Invalid texture coordinate record.")
                }
                texcoords.append(MeshFloat2(x: u, y: v))

            case "vn":
                guard parts.count >= 4,
                      let x = Float(parts[1]),
                      let y = Float(parts[2]),
                      let z = Float(parts[3]) else {
                    throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "Invalid normal record.")
                }
                normals.append(MeshFloat3(x: x, y: y, z: z))

            case "o":
                let objectName = parts.dropFirst().joined(separator: " ")
                currentObjectName = objectName.isEmpty ? "unnamed_object_\(lineNumber)" : objectName
                _ = ensureObjectBuilder(
                    for: currentObjectName,
                    objectBuildersByID: &objectBuildersByID,
                    objectIDsByName: &objectIDsByName,
                    objectOrder: &objectOrder
                )

            case "usemtl":
                let materialName = parts.dropFirst().joined(separator: " ")
                currentMaterialName = materialName.isEmpty ? nil : materialName

            case "f":
                let objectID = ensureObjectBuilder(
                    for: currentObjectName,
                    objectBuildersByID: &objectBuildersByID,
                    objectIDsByName: &objectIDsByName,
                    objectOrder: &objectOrder
                )
                let materialSlot = ensureMaterialSlot(
                    for: currentMaterialName,
                    sourceMaterialLibraryName: sourceMaterialLibraryName,
                    materialLibraryExists: materialLibraryExists,
                    materialSlotsByKey: &materialSlotsByKey,
                    materialSlotOrder: &materialSlotOrder
                )
                let submeshID = ensureSubmeshBuilder(
                    objectName: currentObjectName,
                    objectID: objectID,
                    materialSlotID: materialSlot.id,
                    materialDisplayName: materialSlot.displayName,
                    objectBuildersByID: &objectBuildersByID,
                    submeshBuildersByID: &submeshBuildersByID,
                    submeshOrder: &submeshOrder
                )
                try appendFace(
                    parts: parts,
                    lineNumber: lineNumber,
                    positions: positions,
                    texcoords: texcoords,
                    normals: normals,
                    vertices: &vertices,
                    usedVertexMap: &usedVertexMap,
                    submeshBuildersByID: &submeshBuildersByID,
                    objectBuildersByID: &objectBuildersByID,
                    submeshID: submeshID,
                    objectID: objectID
                )

            default:
                break
            }
        }

        let materialSlots = materialSlotOrder.compactMap { materialSlotsByKey[$0] }.map {
            MeshRuntimeMaterialSlot(
                id: $0.id,
                displayName: $0.displayName,
                sourceMaterialName: $0.sourceMaterialName,
                usesDefaultMaterial: true,
                fallbackBaseColor: $0.fallbackBaseColor,
                fallbackReason: $0.fallbackReason
            )
        }

        var flattenedIndices: [UInt32] = []
        var submeshes: [MeshRuntimeSubmesh] = []
        var overallBounds = BoundsAccumulator()
        for submeshID in submeshOrder {
            guard let builder = submeshBuildersByID[submeshID] else {
                continue
            }
            let bounds = try builder.bounds.finalize()
            let indexOffset = flattenedIndices.count
            flattenedIndices.append(contentsOf: builder.indices)
            submeshes.append(
                MeshRuntimeSubmesh(
                    id: builder.id,
                    displayName: builder.displayName,
                    objectID: builder.objectID,
                    materialSlotID: builder.materialSlotID,
                    indexOffset: indexOffset,
                    indexCount: builder.indices.count,
                    triangleCount: builder.indices.count / 3,
                    bounds: bounds
                )
            )
            overallBounds.include(bounds.min)
            overallBounds.include(bounds.max)
        }

        let objects = try objectOrder.compactMap { objectID -> MeshRuntimeObject? in
            guard let builder = objectBuildersByID[objectID] else {
                return nil
            }
            return MeshRuntimeObject(
                id: builder.id,
                displayName: builder.displayName,
                submeshIDs: builder.submeshIDs,
                bounds: try builder.bounds.finalize()
            )
        }

        let sourceRelativePath: String
        if let sourceRelativePathOverride {
            sourceRelativePath = sourceRelativePathOverride
        } else {
            sourceRelativePath = try relativePath(from: sourceRoot, to: inputURL)
        }
        let generatedAt = ISO8601DateFormatter().string(from: Date())
        let asset = MeshRuntimeAsset(
            assetID: assetID,
            displayName: displayName,
            sourceRelativePath: sourceRelativePath,
            sourceMaterialLibraryName: sourceMaterialLibraryName,
            generatedBy: "Tools/AssetPipeline/ObjMeshImporter.swift",
            generatedAt: generatedAt,
            vertices: vertices,
            indices: flattenedIndices,
            materialSlots: materialSlots,
            submeshes: submeshes,
            objects: objects,
            bounds: try overallBounds.finalize()
        )

        let manifestEntry = MeshAssetManifestEntry(
            assetID: assetID,
            displayName: displayName,
            sourceRelativePath: sourceRelativePath,
            resourceBasename: "\(assetID).meshasset",
            resourceExtension: "json",
            preferredSubdirectory: preferredBundleSubdirectory,
            objectIDs: objects.map(\.id),
            bounds: asset.bounds
        )

        return ImportResult(asset: asset, manifestEntry: manifestEntry)
    }

    private static func appendFace(
        parts: [String],
        lineNumber: Int,
        positions: [MeshFloat3],
        texcoords: [MeshFloat2],
        normals: [MeshFloat3],
        vertices: inout [MeshRuntimeVertex],
        usedVertexMap: inout [OBJIndexTriplet: UInt32],
        submeshBuildersByID: inout [String: SubmeshBuilder],
        objectBuildersByID: inout [String: ObjectBuilder],
        submeshID: String,
        objectID: String
    ) throws {
        guard var submeshBuilder = submeshBuildersByID[submeshID],
              var objectBuilder = objectBuildersByID[objectID] else {
            throw ObjMeshImporterError.invalidValue("Missing submesh/object builder while importing face.")
        }

        let vertexReferences = try parts.dropFirst().map {
            try parseFaceVertexReference(
                rawValue: $0,
                lineNumber: lineNumber,
                positionCount: positions.count,
                texcoordCount: texcoords.count,
                normalCount: normals.count
            )
        }
        guard vertexReferences.count >= 3 else {
            throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "Face must contain at least three corners.")
        }

        for cornerIndex in 1..<(vertexReferences.count - 1) {
            let triangle = [
                vertexReferences[0],
                vertexReferences[cornerIndex],
                vertexReferences[cornerIndex + 1]
            ]

            for reference in triangle {
                let vertexIndex: UInt32
                if let cachedIndex = usedVertexMap[reference] {
                    vertexIndex = cachedIndex
                } else {
                    let position = positions[reference.position]
                    let texcoord = reference.texcoord.map { texcoords[$0] } ?? .zero
                    let normal = reference.normal.map { normals[$0] } ?? .zero
                    let createdIndex = UInt32(vertices.count)
                    vertices.append(
                        MeshRuntimeVertex(
                            position: position,
                            normal: normal,
                            uv: texcoord
                        )
                    )
                    usedVertexMap[reference] = createdIndex
                    vertexIndex = createdIndex
                }

                submeshBuilder.indices.append(vertexIndex)
                let position = positions[reference.position]
                submeshBuilder.bounds.include(position)
                objectBuilder.bounds.include(position)
            }
        }

        submeshBuildersByID[submeshID] = submeshBuilder
        objectBuildersByID[objectID] = objectBuilder
    }

    private static func parseFaceVertexReference(
        rawValue: String,
        lineNumber: Int,
        positionCount: Int,
        texcoordCount: Int,
        normalCount: Int
    ) throws -> OBJIndexTriplet {
        let parts = rawValue.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let positionPart = parts.first,
              let positionIndex = resolveOBJIndex(positionPart, count: positionCount) else {
            throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "Face corner is missing a valid position index.")
        }

        let texcoordIndex: Int?
        if parts.count > 1, !parts[1].isEmpty {
            texcoordIndex = try resolveOptionalOBJIndex(parts[1], count: texcoordCount, lineNumber: lineNumber)
        } else {
            texcoordIndex = nil
        }

        let normalIndex: Int?
        if parts.count > 2, !parts[2].isEmpty {
            normalIndex = try resolveOptionalOBJIndex(parts[2], count: normalCount, lineNumber: lineNumber)
        } else {
            normalIndex = nil
        }

        return OBJIndexTriplet(position: positionIndex, texcoord: texcoordIndex, normal: normalIndex)
    }

    private static func resolveOptionalOBJIndex(_ rawValue: String, count: Int, lineNumber: Int) throws -> Int {
        guard let resolved = resolveOBJIndex(rawValue, count: count) else {
            throw ObjMeshImporterError.invalidOBJ(line: lineNumber, reason: "OBJ index '\(rawValue)' is out of bounds.")
        }
        return resolved
    }

    private static func resolveOBJIndex(_ rawValue: String, count: Int) -> Int? {
        guard let rawIndex = Int(rawValue), rawIndex != 0 else {
            return nil
        }

        let resolved: Int
        if rawIndex > 0 {
            resolved = rawIndex - 1
        } else {
            resolved = count + rawIndex
        }

        guard resolved >= 0, resolved < count else {
            return nil
        }
        return resolved
    }

    private static func ensureObjectBuilder(
        for objectName: String,
        objectBuildersByID: inout [String: ObjectBuilder],
        objectIDsByName: inout [String: String],
        objectOrder: inout [String]
    ) -> String {
        if let existingID = objectIDsByName[objectName] {
            return existingID
        }

        let baseID = sanitizedIdentifier(from: objectName)
        let objectID = uniqueIdentifier(base: baseID, used: Set(objectOrder))
        objectIDsByName[objectName] = objectID
        objectOrder.append(objectID)
        objectBuildersByID[objectID] = ObjectBuilder(
            id: objectID,
            displayName: objectName
        )
        return objectID
    }

    private static func ensureMaterialSlot(
        for materialName: String?,
        sourceMaterialLibraryName: String?,
        materialLibraryExists: Bool,
        materialSlotsByKey: inout [String: MaterialSlotBuilder],
        materialSlotOrder: inout [String]
    ) -> MaterialSlotBuilder {
        let materialKey = materialName ?? "__default__"
        if let existing = materialSlotsByKey[materialKey] {
            return existing
        }

        let displayName = materialName ?? "DefaultMaterial"
        let idBase = sanitizedIdentifier(from: displayName)
        let usedSlotIDs = Set(materialSlotsByKey.values.map(\.id))
        let slotID = uniqueIdentifier(base: idBase, used: usedSlotIDs)
        let fallbackReason: String?
        if let materialName {
            if let sourceMaterialLibraryName, !materialLibraryExists {
                fallbackReason = "Referenced material library '\(sourceMaterialLibraryName)' was not found beside the OBJ; using the engine default material for '\(materialName)'."
            } else {
                fallbackReason = "Stage 1 preserves the authored material slot '\(materialName)' but still uses the engine default material until the material pipeline is implemented."
            }
        } else {
            fallbackReason = "OBJ geometry did not declare a material; using the engine default material."
        }

        let builder = MaterialSlotBuilder(
            id: slotID,
            displayName: displayName,
            sourceMaterialName: materialName,
            fallbackBaseColor: .neutralGray,
            fallbackReason: fallbackReason
        )
        materialSlotsByKey[materialKey] = builder
        materialSlotOrder.append(materialKey)
        return builder
    }

    private static func ensureSubmeshBuilder(
        objectName: String,
        objectID: String,
        materialSlotID: String,
        materialDisplayName: String,
        objectBuildersByID: inout [String: ObjectBuilder],
        submeshBuildersByID: inout [String: SubmeshBuilder],
        submeshOrder: inout [String]
    ) -> String {
        let compositeID = "\(objectID)__\(materialSlotID)"
        if submeshBuildersByID[compositeID] != nil {
            return compositeID
        }

        submeshOrder.append(compositeID)
        submeshBuildersByID[compositeID] = SubmeshBuilder(
            id: compositeID,
            displayName: "\(objectName) / \(materialDisplayName)",
            objectID: objectID,
            materialSlotID: materialSlotID
        )
        if var objectBuilder = objectBuildersByID[objectID] {
            objectBuilder.submeshIDs.append(compositeID)
            objectBuildersByID[objectID] = objectBuilder
        }
        return compositeID
    }

    private static func referencedMaterialLibrary(in contents: String) -> String? {
        for rawLine in contents.components(separatedBy: .newlines) {
            guard let line = trimmedLine(from: rawLine) else {
                continue
            }
            if line.hasPrefix("mtllib ") {
                return String(line.dropFirst("mtllib ".count))
            }
        }
        return nil
    }

    private static func trimmedLine(from rawLine: String) -> String? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.hasPrefix("#") else {
            return nil
        }
        return line
    }

    private static func sanitizedIdentifier(from rawValue: String) -> String {
        let collapsed = rawValue
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return collapsed.isEmpty ? "unnamed" : collapsed
    }

    private static func uniqueIdentifier(base: String, used: Set<String>) -> String {
        guard used.contains(base) else {
            return base
        }

        var suffix = 2
        while used.contains("\(base)_\(suffix)") {
            suffix += 1
        }
        return "\(base)_\(suffix)"
    }

    private static func relativePath(from root: URL, to url: URL) throws -> String {
        let rootComponents = root.standardizedFileURL.pathComponents
        let urlComponents = url.standardizedFileURL.pathComponents
        guard urlComponents.starts(with: rootComponents) else {
            throw ObjMeshImporterError.invalidRelativePath(url)
        }
        return urlComponents.dropFirst(rootComponents.count).joined(separator: "/")
    }

    private static func writeAsset(_ asset: MeshRuntimeAsset, to url: URL) throws {
        let stabilizedAsset = stabilizedAssetTimestamp(
            for: asset,
            existingAssetURL: url
        )
        try writeJSON(stabilizedAsset, to: url)
    }

    private static func stabilizedAssetTimestamp(
        for asset: MeshRuntimeAsset,
        existingAssetURL: URL
    ) -> MeshRuntimeAsset {
        guard let existingData = try? Data(contentsOf: existingAssetURL),
              let existingAsset = try? JSONDecoder().decode(MeshRuntimeAsset.self, from: existingData) else {
            return asset
        }

        var comparableAsset = asset
        comparableAsset.generatedAt = existingAsset.generatedAt
        guard comparableAsset == existingAsset else {
            return asset
        }

        var stabilizedAsset = asset
        stabilizedAsset.generatedAt = existingAsset.generatedAt
        return stabilizedAsset
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        if let existingData = try? Data(contentsOf: url), existingData == data {
            return
        }
        try data.write(to: url, options: .atomic)
    }

    private static func updateManifest(
        at manifestURL: URL,
        with entry: MeshAssetManifestEntry
    ) throws {
        let generatedAt = ISO8601DateFormatter().string(from: Date())
        let manifest: MeshAssetManifest
        if FileManager.default.fileExists(atPath: manifestURL.path) {
            do {
                let data = try Data(contentsOf: manifestURL)
                var decoded = try JSONDecoder().decode(MeshAssetManifest.self, from: data)
                let existingManifest = decoded
                decoded.meshes.removeAll(where: { $0.assetID == entry.assetID })
                decoded.meshes.append(entry)
                decoded.meshes.sort(by: { $0.assetID < $1.assetID })
                decoded.generatedBy = "Tools/AssetPipeline/ObjMeshImporter.swift"
                decoded.generatedAt = generatedAt
                manifest = stabilizedManifestTimestamp(
                    for: decoded,
                    existingManifest: existingManifest
                )
            } catch {
                throw ObjMeshImporterError.manifestDecodingFailed(manifestURL, error)
            }
        } else {
            manifest = MeshAssetManifest(
                generatedBy: "Tools/AssetPipeline/ObjMeshImporter.swift",
                generatedAt: generatedAt,
                meshes: [entry]
            )
        }

        let directory = manifestURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeJSON(manifest, to: manifestURL)
    }

    private static func stabilizedManifestTimestamp(
        for manifest: MeshAssetManifest,
        existingManifest: MeshAssetManifest
    ) -> MeshAssetManifest {
        var comparableManifest = manifest
        comparableManifest.generatedAt = existingManifest.generatedAt
        guard comparableManifest == existingManifest else {
            return manifest
        }

        var stabilizedManifest = manifest
        stabilizedManifest.generatedAt = existingManifest.generatedAt
        return stabilizedManifest
    }
}

@main
private struct ObjMeshImporterMain {
    static func main() {
        do {
            let options = try ImportOptions(arguments: CommandLine.arguments)
            try ObjMeshImporter.run(options: options)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
}
