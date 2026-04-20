import Foundation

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

    var visualSteeringSignMultiplier: Float {
        switch self {
        case .positiveX:
            return 1
        case .negativeX:
            return -1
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

/// Shared vehicle-object layout inferred from imported mesh metadata. Preview
/// and racing paths both rely on this seam so wheel articulation stays driven
/// by asset object IDs instead of duplicating renderer-facing override logic.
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
        let resolvedSteeringRadians = steeringRadians * forwardAxis.visualSteeringSignMultiplier
        return RenderTransform3D(
            translation: .zero,
            rotationEulerRadians: RenderVector3(
                x: 0,
                y: resolvedSteeringRadians,
                z: wheelSpinRadians
            ),
            rotationOrder: .yThenZThenX,
            scale: .one
        )
    }

    private static func forwardAxis(for assetID: RenderMeshAssetID) -> VehicleMeshForwardAxis {
        if assetID == .lowPolyCar1 {
            return .negativeX
        }

        return .positiveX
    }
}
