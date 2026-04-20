import Foundation

/// Result of advancing a vehicle pose with frozen speed and steering over one
/// small time step. The predictor and real dynamics both consume this so
/// turning direction, traveled distance, and yaw integration cannot drift apart.
struct VehicleArcAdvanceResult: Equatable {
    var transform: RenderTransform3D
    var traveledDistanceMeters: Float
    var yawRateRadiansPerSecond: Float
}

/// Shared constant-steering kinematics used by both the real vehicle update and
/// future trajectory prediction. Keeping wheelbase and yaw sign in one place is
/// the root-cause fix for "car turns one way, prediction bends the other way".
struct VehicleArcKinematics: Equatable {
    var wheelbaseMeters: Float

    static let racingDefault = VehicleArcKinematics(wheelbaseMeters: 2.55)

    func yawRate(
        speedMetersPerSecond: Float,
        steeringRadians: Float
    ) -> Float {
        guard abs(wheelbaseMeters) > 0.0001 else {
            return 0
        }

        return -tan(steeringRadians) * speedMetersPerSecond / wheelbaseMeters
    }

    func forwardVector(yawRadians: Float) -> RenderVector3 {
        RenderVector3(
            x: cos(yawRadians),
            y: 0,
            z: -sin(yawRadians)
        )
    }

    func advancePoseConstantSpeed(
        from transform: RenderTransform3D,
        speedMetersPerSecond: Float,
        steeringRadians: Float,
        deltaTime: Float
    ) -> VehicleArcAdvanceResult {
        let safeDeltaTime = max(deltaTime, 0)
        let resolvedYawRate = yawRate(
            speedMetersPerSecond: speedMetersPerSecond,
            steeringRadians: steeringRadians
        )
        let nextYaw = normalizedAngle(
            transform.rotationEulerRadians.y + (resolvedYawRate * safeDeltaTime)
        )
        let traveledDistanceMeters = speedMetersPerSecond * safeDeltaTime

        var nextTransform = transform
        nextTransform.rotationEulerRadians.y = nextYaw
        nextTransform.translation = transform.translation
            + scaled(forwardVector(yawRadians: nextYaw), by: traveledDistanceMeters)

        return VehicleArcAdvanceResult(
            transform: nextTransform,
            traveledDistanceMeters: traveledDistanceMeters,
            yawRateRadiansPerSecond: resolvedYawRate
        )
    }

    private func normalizedAngle(_ angle: Float) -> Float {
        let fullTurn = Float.pi * 2
        var wrapped = angle.truncatingRemainder(dividingBy: fullTurn)
        if wrapped < 0 {
            wrapped += fullTurn
        }
        return wrapped
    }

    private func scaled(_ vector: RenderVector3, by scalar: Float) -> RenderVector3 {
        RenderVector3(
            x: vector.x * scalar,
            y: vector.y * scalar,
            z: vector.z * scalar
        )
    }
}
