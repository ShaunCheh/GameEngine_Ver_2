import Foundation

/// Projects the moving car back onto the shared parametric oval so race rules
/// stay stable even though rendering uses a static mesh asset. This system also
/// owns the first lightweight "wall" behavior by damping and clamping vehicles
/// that leave the legal track band.
struct TrackProjectionSystem: RacingWorldSystem {
    private let wallRecoveryBlendMin: Float = 0.2
    private let wallRecoveryBlendMax: Float = 0.65
    private let wallMinimumSpeedMultiplier: Float = 0.18

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        let forwardHint = trackForwardVector(
            yawRadians: world.playerCar.transform.rotationEulerRadians.y
        )
        let projection = world.track.project(
            worldPosition: world.playerCar.transform.translation,
            forwardHint: forwardHint
        )
        world.trackProjection = TrackProjectionState(projection: projection)

        guard world.session.phase == .ready,
              abs(world.playerCar.forwardSpeedMetersPerSecond) < 0.0001 else {
            applyTrackConstraints(
                to: &world.playerCar,
                track: world.track,
                projection: projection
            )
            return
        }

        let spawnPose = world.track.defaultSpawnPose()
        world.trackProjection = TrackProjectionState(
            projection: world.track.project(
                worldPosition: spawnPose.worldPosition,
                forwardHint: spawnPose.forward
            )
        )
        world.playerCar.transform.translation = spawnPose.worldPosition
        world.playerCar.transform.rotationEulerRadians.y = spawnPose.yawRadians
    }

    private func applyTrackConstraints(
        to playerCar: inout PlayerCarState,
        track: RaceTrackConfiguration,
        projection: TrackProjectionResult
    ) {
        // Keep the car grounded on the flat stadium surface even when no wall
        // correction is needed.
        playerCar.transform.translation.y = projection.pose.worldPosition.y

        guard projection.isOutsideTrackBounds else {
            return
        }

        let overflow = abs(projection.rawLateralOffset) - track.specification.halfTrackWidth
        let recoveryAlpha = clampedTrackValue(
            overflow / max(track.specification.wallPadding, 0.25),
            min: 0,
            max: 1
        )
        let yawBlend = interpolatedTrackValue(
            from: wallRecoveryBlendMin,
            to: wallRecoveryBlendMax,
            alpha: recoveryAlpha
        )

        playerCar.transform.translation = projection.pose.worldPosition
        playerCar.transform.rotationEulerRadians.y = interpolatedAngle(
            from: playerCar.transform.rotationEulerRadians.y,
            to: projection.pose.yawRadians,
            alpha: yawBlend
        )
        playerCar.forwardSpeedMetersPerSecond *= interpolatedTrackValue(
            from: 0.45,
            to: wallMinimumSpeedMultiplier,
            alpha: recoveryAlpha
        )
        playerCar.frontWheelSteeringRadians *= 1 - (recoveryAlpha * 0.65)
    }
}

private func clampedTrackValue(
    _ value: Float,
    min minimum: Float,
    max maximum: Float
) -> Float {
    Swift.min(Swift.max(value, minimum), maximum)
}

private func interpolatedTrackValue(from start: Float, to end: Float, alpha: Float) -> Float {
    start + ((end - start) * alpha)
}

private func interpolatedAngle(from start: Float, to end: Float, alpha: Float) -> Float {
    let fullTurn = Float.pi * 2
    var delta = (end - start).truncatingRemainder(dividingBy: fullTurn)
    if delta > Float.pi {
        delta -= fullTurn
    } else if delta < -Float.pi {
        delta += fullTurn
    }

    return normalizedTrackAngle(start + (delta * alpha))
}

private func normalizedTrackAngle(_ angle: Float) -> Float {
    let fullTurn = Float.pi * 2
    var wrapped = angle.truncatingRemainder(dividingBy: fullTurn)
    if wrapped < 0 {
        wrapped += fullTurn
    }
    return wrapped
}

private func trackForwardVector(yawRadians: Float) -> RenderVector3 {
    RenderVector3(
        x: cos(yawRadians),
        y: 0,
        z: -sin(yawRadians)
    )
}
