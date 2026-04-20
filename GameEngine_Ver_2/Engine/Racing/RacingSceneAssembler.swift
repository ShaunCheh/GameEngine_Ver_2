import Foundation

/// Translates immutable racing-world state into the renderer-facing scene
/// contract. Stage 0 keeps this assembly step separate so later systems can
/// grow independently from the render snapshot layout.
struct RacingSceneAssembler {
    var clearColor = RenderClearColor(
        red: 0.07,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    )
    private let playerVehicleAssetID: RenderMeshAssetID
    private let playerVehicleLayout: VehicleMeshLayout?
    private let trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.07,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        playerVehicleAssetID: RenderMeshAssetID = .lowPolyCar1,
        assetCatalog: MeshAssetCatalog? = nil,
        trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration = TrajectoryPredictionConfiguration()
    ) {
        self.clearColor = clearColor
        self.playerVehicleAssetID = playerVehicleAssetID
        self.playerVehicleLayout = VehicleMeshLayout.resolve(
            for: playerVehicleAssetID,
            using: assetCatalog
        )
        self.trajectoryPredictionConfiguration = trajectoryPredictionConfiguration
    }

    func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
        let carPosition = world.playerCar.transform.translation
        let vehicleLayout = resolvedPlayerVehicleLayout(for: world.playerCar.assetID)
        let camera = RenderCamera3D(
            position: carPosition + world.camera.worldFollowOffset,
            target: carPosition + world.camera.targetOffset,
            up: .unitY,
            verticalFieldOfViewRadians: .pi / 4,
            nearZ: 0.1,
            farZ: 120
        )

        return RenderFrameSnapshot(
            clearColor: clearColor,
            camera: camera,
            meshInstances: [
                RenderMeshInstance(
                    assetID: world.track.renderAssetID,
                    transform: world.track.worldTransform,
                    objectOverrides: [],
                    submeshOverrides: []
                ),
                RenderMeshInstance(
                    assetID: world.playerCar.assetID,
                    transform: playerVehicleTransform(for: world.playerCar, layout: vehicleLayout),
                    objectOverrides: playerVehicleObjectOverrides(for: world.playerCar, layout: vehicleLayout),
                    submeshOverrides: []
                )
            ],
            raceHUD: raceHUDSnapshot(from: world),
            steeringIndicator: steeringIndicatorSnapshot(from: world),
            triangle: nil
        )
    }

    private func resolvedPlayerVehicleLayout(for assetID: RenderMeshAssetID) -> VehicleMeshLayout? {
        if assetID == playerVehicleAssetID {
            return playerVehicleLayout
        }

        return VehicleMeshLayout.fallback(for: assetID)
    }

    private func playerVehicleTransform(
        for playerCar: PlayerCarState,
        layout: VehicleMeshLayout?
    ) -> RenderTransform3D {
        layout?.orientedTransform(from: playerCar.transform) ?? playerCar.transform
    }

    private func playerVehicleObjectOverrides(
        for playerCar: PlayerCarState,
        layout: VehicleMeshLayout?
    ) -> [RenderMeshObjectOverride] {
        return layout?.objectOverrides(
            wheelSpinRadians: playerCar.wheelSpinRadians,
            frontWheelSteeringRadians: playerCar.frontWheelSteeringRadians
        ) ?? []
    }

    private func raceHUDSnapshot(from world: RaceWorld) -> RenderRaceHUDSnapshot {
        RenderRaceHUDSnapshot(
            currentLap: world.session.currentLap,
            targetLaps: world.session.targetLaps,
            elapsedTime: world.session.elapsedTime,
            restartButton: world.hud.showRestartButton
                ? RenderRaceHUDRestartButton(
                    normalizedSafeAreaFrame: RenderNormalizedRect(
                        x: 0.33,
                        y: 0.30,
                        width: 0.34,
                        height: 0.11
                    )
                )
                : nil
        )
    }

    private func steeringIndicatorSnapshot(from world: RaceWorld) -> RenderSteeringIndicatorSnapshot {
        RenderSteeringIndicatorSnapshot(
            steeringInput: clampedSteeringInput(world.playerCar.steeringInput)
        )
    }

    private func clampedSteeringInput(_ value: Float) -> Float {
        Swift.min(Swift.max(value, -1), 1)
    }
}
