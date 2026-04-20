import Foundation

/// Owns the mutable vehicle-motion cache that later stages will turn into the
/// real arcade driving model. Stage 2 only updates steering/wheel pose so the
/// downstream scene assembly can already depend on a stable vehicle-state seam.
struct VehicleDynamicsSystem: RacingWorldSystem {
    private let maxVisualSteeringRadians: Float = .pi / 6
    private let visualResponseRate: Float = 10
    private let wheelSpinRadiansPerMeter: Float = 1.75

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase != .finished else {
            return
        }

        let interpolationAlpha = clamped(
            Float(context.deltaTime) * visualResponseRate,
            min: 0,
            max: 1
        )
        let steeringTarget = world.playerCar.steeringInput * maxVisualSteeringRadians

        world.playerCar.frontWheelSteeringRadians = interpolated(
            from: world.playerCar.frontWheelSteeringRadians,
            to: steeringTarget,
            alpha: interpolationAlpha
        )

        let traveledDistance = world.playerCar.forwardSpeedMetersPerSecond * Float(context.deltaTime)
        world.playerCar.wheelSpinRadians = normalizedAngle(
            world.playerCar.wheelSpinRadians + (traveledDistance * wheelSpinRadiansPerMeter)
        )
    }
}

private func interpolated(from start: Float, to end: Float, alpha: Float) -> Float {
    start + ((end - start) * alpha)
}

private func clamped(
    _ value: Float,
    min minimum: Float,
    max maximum: Float
) -> Float {
    Swift.min(Swift.max(value, minimum), maximum)
}

private func normalizedAngle(_ angle: Float) -> Float {
    let fullTurn = Float.pi * 2
    var wrapped = angle.truncatingRemainder(dividingBy: fullTurn)
    if wrapped < 0 {
        wrapped += fullTurn
    }
    return wrapped
}
