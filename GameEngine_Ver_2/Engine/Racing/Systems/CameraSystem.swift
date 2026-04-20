import Foundation

/// Derives a follow-camera rig from the track-aligned vehicle state. The camera
/// contract stays renderer-facing and immutable, while this system owns the
/// gameplay-side decisions about chase distance and look-ahead direction.
struct CameraSystem: RacingWorldSystem {
    private let baseFollowDistance: Float = 8.5
    private let baseFollowHeight: Float = 3.4
    private let maxFollowDistanceGain: Float = 2
    private let baseLookAheadDistance: Float = 2.8
    private let maxLookAheadGain: Float = 2.2
    private let steeringLookBias: Float = 1.2

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let speedFactor = clampedCameraValue(
            abs(world.playerCar.forwardSpeedMetersPerSecond) / 20,
            min: 0,
            max: 1
        )
        let followDistance = baseFollowDistance + (speedFactor * maxFollowDistanceGain)
        let lookAheadDistance = baseLookAheadDistance + (speedFactor * maxLookAheadGain)
        let steeringBias = world.playerCar.steeringInput * steeringLookBias

        let verticalFollowOffset = RenderVector3(x: 0, y: baseFollowHeight, z: 0)
        let targetHeightOffset = RenderVector3(x: 0, y: 1.1, z: 0)

        world.camera.worldFollowOffset =
            scaled(world.trackProjection.forward, by: -followDistance)
            + scaled(world.trackProjection.outward, by: -steeringBias)
            + verticalFollowOffset
        world.camera.targetOffset =
            scaled(world.trackProjection.forward, by: lookAheadDistance)
            + scaled(world.trackProjection.outward, by: steeringBias)
            + targetHeightOffset
    }
}

private func scaled(_ vector: RenderVector3, by scalar: Float) -> RenderVector3 {
    RenderVector3(
        x: vector.x * scalar,
        y: vector.y * scalar,
        z: vector.z * scalar
    )
}

private func clampedCameraValue(_ value: Float, min minimum: Float, max maximum: Float) -> Float {
    Swift.min(Swift.max(value, minimum), maximum)
}
