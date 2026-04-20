import Foundation

@MainActor
/// Stage 2 upgrades the racing path from a passive world container into a real
/// system-driven engine: inputs, vehicle state, track projection, lap timing,
/// race flow, and camera state all advance in a fixed order before scene
/// assembly publishes the immutable render snapshot.
final class RacingGameEngine: RenderableEngineCore, RaceOverlayAwareEngineCore {
    private var world: RaceWorld
    private let systems: [any RacingWorldSystem]
    private let sceneAssembler: RacingSceneAssembler

    init(
        world: RaceWorld? = nil,
        systems: [any RacingWorldSystem]? = nil,
        sceneAssembler: RacingSceneAssembler? = nil
    ) {
        self.world = world ?? RaceWorld()
        self.systems = systems ?? Self.defaultSystems()
        self.sceneAssembler = sceneAssembler ?? RacingSceneAssembler()
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        update(deltaTime: deltaTime, input: input, virtualControls: .disabled)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        update(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls,
            raceOverlayActions: .none
        )
    }

    func update(
        deltaTime: TimeInterval,
        input: InputFrame,
        virtualControls: VirtualControlsState,
        raceOverlayActions: RaceOverlayActions
    ) {
        if raceOverlayActions.restartRequested {
            world = Self.makeResetWorld(from: world)
        }

        let context = RacingSystemContext(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls
        )

        for system in systems {
            system.update(world: &world, context: context)
        }
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        sceneAssembler.makeRenderFrameSnapshot(from: world)
    }

    private static func defaultSystems() -> [any RacingWorldSystem] {
        [
            VehicleInputMappingSystem(),
            VehicleDynamicsSystem(),
            TrackProjectionSystem(),
            LapTimingSystem(),
            RaceFlowSystem(),
            CameraSystem()
        ]
    }

    private static func makeResetWorld(from existingWorld: RaceWorld) -> RaceWorld {
        var playerCar = PlayerCarState()
        playerCar.assetID = existingWorld.playerCar.assetID

        var session = RaceSessionState()
        session.targetLaps = existingWorld.session.targetLaps

        return RaceWorld(
            playerCar: playerCar,
            track: existingWorld.track,
            session: session
        )
    }
}
