import Foundation

/// Builds the gameplay-facing track projection cache from the shared
/// parameterized oval definition instead of from mesh triangles. Stage 2 keeps
/// the behavior intentionally conservative: it seeds and maintains a stable
/// projection seam now, then Stage 4 can upgrade the system to real world-space
/// projection without changing the rest of the engine architecture.
struct TrackProjectionSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let pose = world.track.pose(
            progress: world.trackProjection.lapProgress,
            laneOffset: world.trackProjection.lateralOffset
        )
        world.trackProjection = TrackProjectionState(pose: pose)

        // Before vehicle dynamics start owning translation in Stage 4, keep the
        // car snapped onto the configured spawn pose while the session is idle.
        guard world.session.phase == .ready,
              abs(world.playerCar.forwardSpeedMetersPerSecond) < 0.0001 else {
            return
        }

        world.playerCar.transform.translation = pose.worldPosition
        world.playerCar.transform.rotationEulerRadians.y = pose.yawRadians
    }
}
