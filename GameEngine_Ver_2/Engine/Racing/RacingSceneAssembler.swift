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

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.07,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        playerVehicleAssetID: RenderMeshAssetID = .lowPolyCar1,
        assetCatalog: MeshAssetCatalog? = nil
    ) {
        self.clearColor = clearColor
        self.playerVehicleAssetID = playerVehicleAssetID
        self.playerVehicleLayout = VehicleMeshLayout.resolve(
            for: playerVehicleAssetID,
            using: assetCatalog
        )
    }

    func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
        let carPosition = world.playerCar.transform.translation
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
                    transform: world.playerCar.transform,
                    objectOverrides: playerVehicleObjectOverrides(for: world.playerCar),
                    submeshOverrides: []
                )
            ],
            raceHUD: raceHUDSnapshot(from: world),
            triangle: nil
        )
    }

    private func playerVehicleObjectOverrides(for playerCar: PlayerCarState) -> [RenderMeshObjectOverride] {
        let layout: VehicleMeshLayout?
        if playerCar.assetID == playerVehicleAssetID {
            layout = playerVehicleLayout
        } else {
            layout = VehicleMeshLayout.fallback(for: playerCar.assetID)
        }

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
}
