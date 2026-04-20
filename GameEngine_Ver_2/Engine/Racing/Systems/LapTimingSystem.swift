import Foundation

/// Owns race-clock accumulation behind a dedicated system seam. Stage 2 only
/// advances elapsed time while the session is marked running; Stage 5 will add
/// lap counting and start/finish gate debouncing on top of the same contract.
struct LapTimingSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase == .running else {
            return
        }

        world.session.elapsedTime += max(context.deltaTime, 0)
    }
}
