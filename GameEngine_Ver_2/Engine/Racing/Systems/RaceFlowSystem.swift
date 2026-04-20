import Foundation

/// Centralizes high-level race-state transitions so finish logic, HUD behavior,
/// and later restart handling do not leak into vehicle or rendering code.
struct RaceFlowSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        world.session.targetLaps = max(world.session.targetLaps, 1)
        world.session.completedLaps = min(
            max(world.session.completedLaps, 0),
            world.session.targetLaps
        )

        if world.session.completedLaps >= world.session.targetLaps {
            world.session.phase = .finished
        }

        if world.session.phase == .finished {
            world.playerCar.steeringInput = 0
            world.playerCar.throttleInput = 0
            world.playerCar.brakeInput = 0
            world.playerCar.forwardSpeedMetersPerSecond = 0
        }

        world.hud.showRestartButton = world.session.phase == .finished
    }
}
