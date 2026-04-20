import Foundation

@MainActor
/// Stage 0 freezes the future racing-engine ownership model: systems mutate the
/// world in order, then a separate assembler produces the immutable render
/// snapshot consumed by renderers.
final class RacingGameEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private var world: RaceWorld
    private let systems: [any RacingWorldSystem]
    private let sceneAssembler: RacingSceneAssembler

    init(
        world: RaceWorld? = nil,
        systems: [any RacingWorldSystem] = [],
        sceneAssembler: RacingSceneAssembler? = nil
    ) {
        self.world = world ?? RaceWorld()
        self.systems = systems
        self.sceneAssembler = sceneAssembler ?? RacingSceneAssembler()
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        update(deltaTime: deltaTime, input: input, virtualControls: .disabled)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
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
}
