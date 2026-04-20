import Foundation

@MainActor
/// Minimal vertical slice for the future racing engine scene contract.
/// Stage 2 keeps this engine focused on a single imported car asset plus an
/// orbiting preview camera, while later stages can grow it into a full
/// `RacingGameEngine` without changing the runtime-to-renderer handoff shape.
final class CarPreviewEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private struct PreviewRig {
        var target: RenderVector3
        var orbitRadius: Float
        var orbitHeight: Float
    }

    private struct PreviewVehiclePose {
        var wheelSpinRadians: Float = 0
        var frontWheelSteeringRadians: Float = 0

        func objectOverrides(for layout: VehicleMeshLayout?) -> [RenderMeshObjectOverride] {
            layout?.objectOverrides(
                wheelSpinRadians: wheelSpinRadians,
                frontWheelSteeringRadians: frontWheelSteeringRadians
            ) ?? []
        }
    }

    private struct PreviewAssetDescriptor {
        var previewRig: PreviewRig
        var previewVehicleLayout: VehicleMeshLayout?
    }

    private let clearColor: RenderClearColor
    private let carAssetID: RenderMeshAssetID
    private let orbitAngularVelocityRadiansPerSecond: Float
    private let previewRig: PreviewRig
    private let previewVehicleLayout: VehicleMeshLayout?
    private var previewVehiclePose = PreviewVehiclePose()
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

        let previewAssetDescriptor = Self.makePreviewAssetDescriptor(
            for: carAssetID,
            using: assetCatalog
        )
        self.previewRig = previewAssetDescriptor.previewRig
        self.previewVehicleLayout = previewAssetDescriptor.previewVehicleLayout
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        advancePreview(deltaTime: deltaTime)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        // Stage 6 still keeps preview controls passive, but the engine now owns
        // a formal vehicle-pose seam (`previewVehiclePose`) so later garage or
        // racing code can drive wheel / steering objects without changing the
        // renderer-facing snapshot contract.
        advancePreview(deltaTime: deltaTime)
    }

    /// Publishes the first formal 3D scene contract in this project: one camera
    /// plus one imported mesh instance. Renderer stages consume these immutable
    /// values instead of reaching back into mutable gameplay state.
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
                    transform: previewVehicleTransform(),
                    objectOverrides: previewVehiclePose.objectOverrides(for: previewVehicleLayout),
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

    private func previewVehicleTransform() -> RenderTransform3D {
        previewVehicleLayout?.orientedTransform(from: .identity) ?? .identity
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
        makePreviewAssetDescriptor(for: assetID, using: assetCatalog).previewRig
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
                previewVehicleLayout: VehicleMeshLayout.fallback(for: assetID)
            )
        }

        do {
            let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
            return PreviewAssetDescriptor(
                previewRig: makePreviewRig(from: asset.bounds),
                previewVehicleLayout: VehicleMeshLayout.resolve(
                    for: assetID,
                    using: assetCatalog
                )
                    ?? VehicleMeshLayout.fallback(for: assetID)
            )
        } catch {
            NSLog(
                "[CarPreviewEngine] kind=previewRigFallback assetID=%@ error=%@",
                assetID.rawValue,
                String(describing: error)
            )
            return PreviewAssetDescriptor(
                previewRig: PreviewRig(
                    target: RenderVector3(x: 0, y: 0.75, z: 0),
                    orbitRadius: 6,
                    orbitHeight: 2.6
                ),
                previewVehicleLayout: VehicleMeshLayout.fallback(for: assetID)
            )
        }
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
