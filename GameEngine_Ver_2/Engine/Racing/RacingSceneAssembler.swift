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
                    objectOverrides: [],
                    submeshOverrides: []
                )
            ],
            triangle: nil
        )
    }
}
