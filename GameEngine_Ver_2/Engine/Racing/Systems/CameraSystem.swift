import Foundation

/// Derives a follow-camera rig from the track-aligned vehicle state. The camera
/// contract stays renderer-facing and immutable, while this system owns the
/// gameplay-side decisions about chase distance and look-ahead direction.
struct CameraSystem: RacingWorldSystem {
    private let baseFollowDistance: Float = 8.8
    private let baseFollowHeight: Float = 3.6
    private let maxFollowDistanceGain: Float = 2.4
    private let baseLookAheadDistance: Float = 3.2
    private let maxLookAheadGain: Float = 2.6
    private let steeringLookBias: Float = 1.2
    private let laneCenteringBias: Float = 0.8

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let speedFactor = clampedCameraValue(
            abs(world.playerCar.forwardSpeedMetersPerSecond) / 20,
            min: 0,
            max: 1
        )
        let followDistance = baseFollowDistance + (speedFactor * maxFollowDistanceGain)
        let lookAheadDistance = baseLookAheadDistance + (speedFactor * maxLookAheadGain)
        // Keep camera look-ahead aligned with the player-facing "right is right"
        // convention after the vehicle yaw sign is flipped in dynamics.
        let steeringBias = -world.playerCar.steeringInput * steeringLookBias
        let laneBias = clampedCameraValue(
            world.trackProjection.clampedLateralOffset
                / max(world.track.specification.halfTrackWidth, 0.1),
            min: -1,
            max: 1
        )
        let vehicleForward = cameraForwardVector(
            yawRadians: world.playerCar.transform.rotationEulerRadians.y
        )
        let blendedForward = normalizedCameraVector(
            scaled(vehicleForward, by: 0.65)
                + scaled(world.trackProjection.forward, by: 0.35),
            fallback: world.trackProjection.forward
        )
        let lateralBias = steeringBias + (laneBias * laneCenteringBias)

        let verticalFollowOffset = RenderVector3(x: 0, y: baseFollowHeight, z: 0)
        let targetHeightOffset = RenderVector3(x: 0, y: 1.1, z: 0)

        world.camera.worldFollowOffset =
            scaled(blendedForward, by: -followDistance)
            + scaled(world.trackProjection.outward, by: -lateralBias)
            + verticalFollowOffset
        world.camera.targetOffset =
            scaled(blendedForward, by: lookAheadDistance)
            + scaled(world.trackProjection.outward, by: steeringBias * 0.5)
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

private func cameraForwardVector(yawRadians: Float) -> RenderVector3 {
    RenderVector3(
        x: cos(yawRadians),
        y: 0,
        z: -sin(yawRadians)
    )
}

private func normalizedCameraVector(
    _ vector: RenderVector3,
    fallback: RenderVector3
) -> RenderVector3 {
    let magnitude = sqrt(
        (vector.x * vector.x)
            + (vector.y * vector.y)
            + (vector.z * vector.z)
    )
    guard magnitude > 0.0001 else {
        return fallback
    }

    return RenderVector3(
        x: vector.x / magnitude,
        y: vector.y / magnitude,
        z: vector.z / magnitude
    )
}
