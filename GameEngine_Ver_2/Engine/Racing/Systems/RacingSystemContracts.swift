import Foundation

/// Frozen per-frame inputs for racing systems. Stage 0 keeps the contract small
/// while reserving a stable seam for later vehicle, lap, HUD, and race-flow
/// systems.
struct RacingSystemContext {
    var deltaTime: TimeInterval
    var input: InputFrame
    var virtualControls: VirtualControlsState
}

@MainActor
protocol RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext)
}
