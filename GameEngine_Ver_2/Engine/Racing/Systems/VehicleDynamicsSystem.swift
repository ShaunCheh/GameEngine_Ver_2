import Foundation

/// Upgrades the placeholder vehicle seam into a simple arcade-driving model.
/// The system owns acceleration, braking, drag, and speed-sensitive steering,
/// while later lap/HUD systems keep consuming only the stable world state.
struct VehicleDynamicsSystem: RacingWorldSystem {
    private let maxForwardAcceleration: Float = 16
    private let maxBrakeDeceleration: Float = 24
    private let rollingResistance: Float = 1.4
    private let aerodynamicDrag: Float = 0.035
    private let brakeDragGain: Float = 2.2
    private let topSpeedMetersPerSecond: Float = 32
    private let steeringWheelbaseMeters: Float = 2.55
    private let lowSpeedSteeringLimitRadians: Float = .pi / 4.8
    private let highSpeedSteeringLimitRadians: Float = .pi / 9
    private let steeringLimitBlendSpeed: Float = 18
    private let steeringResponseRate: Float = 10
    private let launchThrottleThreshold: Float = 0.02
    private let stopSpeedThreshold: Float = 0.05
    private let wheelSpinRadiansPerMeter: Float = 1.75

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase != .finished else {
            return
        }

        let deltaSeconds = Float(max(context.deltaTime, 0))
        guard deltaSeconds > 0 else {
            return
        }

        if world.session.phase == .ready,
           world.playerCar.throttleInput > launchThrottleThreshold {
            world.session.phase = .running
        }

        let currentSpeed = max(world.playerCar.forwardSpeedMetersPerSecond, 0)
        let speedAlpha = clamped(
            currentSpeed / steeringLimitBlendSpeed,
            min: 0,
            max: 1
        )
        let steeringLimit = interpolated(
            from: lowSpeedSteeringLimitRadians,
            to: highSpeedSteeringLimitRadians,
            alpha: speedAlpha
        )
        let interpolationAlpha = clamped(
            deltaSeconds * steeringResponseRate,
            min: 0,
            max: 1
        )
        let steeringTarget = world.playerCar.steeringInput * steeringLimit

        world.playerCar.frontWheelSteeringRadians = interpolated(
            from: world.playerCar.frontWheelSteeringRadians,
            to: steeringTarget,
            alpha: interpolationAlpha
        )

        let throttleAcceleration = world.playerCar.throttleInput * maxForwardAcceleration
        let brakingDeceleration = world.playerCar.brakeInput
            * (maxBrakeDeceleration + (currentSpeed * brakeDragGain))
        let resistiveDeceleration = currentSpeed > 0.0001
            ? rollingResistance + (currentSpeed * currentSpeed * aerodynamicDrag)
            : 0
        let netAcceleration = throttleAcceleration - brakingDeceleration - resistiveDeceleration

        var nextSpeed = clamped(
            currentSpeed + (netAcceleration * deltaSeconds),
            min: 0,
            max: topSpeedMetersPerSecond
        )
        if nextSpeed < stopSpeedThreshold,
           world.playerCar.throttleInput < launchThrottleThreshold {
            nextSpeed = 0
        }

        let averagedSpeed = (currentSpeed + nextSpeed) * 0.5
        // In this world basis, positive yaw rotates the car toward screen-left,
        // so a positive "steer right" wheel angle must produce a negative yaw.
        let yawRate = -tan(world.playerCar.frontWheelSteeringRadians)
            * averagedSpeed
            / steeringWheelbaseMeters
        let nextYaw = normalizedAngle(
            world.playerCar.transform.rotationEulerRadians.y + (yawRate * deltaSeconds)
        )
        let traveledDistance = averagedSpeed * deltaSeconds

        world.playerCar.forwardSpeedMetersPerSecond = nextSpeed
        world.playerCar.transform.rotationEulerRadians.y = nextYaw
        world.playerCar.transform.translation = world.playerCar.transform.translation
            + scaled(forwardVector(yawRadians: nextYaw), by: traveledDistance)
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

private func forwardVector(yawRadians: Float) -> RenderVector3 {
    RenderVector3(
        x: cos(yawRadians),
        y: 0,
        z: -sin(yawRadians)
    )
}

private func scaled(_ vector: RenderVector3, by scalar: Float) -> RenderVector3 {
    RenderVector3(
        x: vector.x * scalar,
        y: vector.y * scalar,
        z: vector.z * scalar
    )
}
