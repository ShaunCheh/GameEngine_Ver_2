import Foundation

/// Shared vehicle-object layout inferred from imported mesh metadata. Preview
/// and racing paths both rely on this seam so wheel articulation stays driven
/// by asset object IDs instead of duplicating renderer-facing override logic.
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
        guard wheelObjects.count >= 2 else {
            return nil
        }

        let frontWheelCount = max(1, wheelObjects.count / 2)
        let frontWheelObjectIDs = Array(wheelObjects.prefix(frontWheelCount).map(\.id))
        let rearWheelObjectIDs = Array(wheelObjects.dropFirst(frontWheelCount).map(\.id))
        guard !frontWheelObjectIDs.isEmpty, !rearWheelObjectIDs.isEmpty else {
            return nil
        }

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

    func objectOverrides(
        wheelSpinRadians: Float,
        frontWheelSteeringRadians: Float
    ) -> [RenderMeshObjectOverride] {
        let frontWheelOverrides = frontWheelObjectIDs.map { objectID in
            RenderMeshObjectOverride(
                objectID: objectID,
                transform: wheelTransform(
                    steeringRadians: frontWheelSteeringRadians,
                    wheelSpinRadians: wheelSpinRadians
                )
            )
        }
        let rearWheelOverrides = rearWheelObjectIDs.map { objectID in
            RenderMeshObjectOverride(
                objectID: objectID,
                transform: wheelTransform(
                    steeringRadians: 0,
                    wheelSpinRadians: wheelSpinRadians
                )
            )
        }

        return frontWheelOverrides + rearWheelOverrides
    }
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
}
