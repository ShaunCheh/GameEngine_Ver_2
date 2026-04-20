import Foundation

/// Minimal request for the first trajectory predictor. Stage 1 keeps it focused
/// on the kinematic inputs that already exist in player-car state so the
/// predictor can be built and verified before world/render contracts grow.
struct VehicleTrajectoryPredictionRequest: Equatable {
    var transform: RenderTransform3D
    var speedMetersPerSecond: Float
    var steeringRadians: Float
    var rangeMode: TrajectoryPredictionRangeMode = .fixedTime(seconds: 0.8)
    var sampleCount: Int = 20
}

/// Immutable output sample produced by the first predictor. Later stages can
/// translate this into world state and render snapshots without changing the
/// underlying kinematic stepping semantics.
struct VehicleTrajectoryPredictionSample: Equatable {
    var transform: RenderTransform3D
    var elapsedTimeSeconds: Float
    var distanceMeters: Float
}

/// Predicts a short constant-speed, constant-steering trajectory by reusing the
/// same kinematics helper that advances the real player car. This is the core
/// stage-1 safeguard against the visual guide bending differently than the car.
struct VehicleTrajectoryPredictor {
    var kinematics: VehicleArcKinematics = .racingDefault

    func predict(
        request: VehicleTrajectoryPredictionRequest
    ) -> [VehicleTrajectoryPredictionSample] {
        let resolvedSampleCount = max(request.sampleCount, 0)
        guard resolvedSampleCount > 0,
              let totalPredictionDuration = totalPredictionDuration(for: request),
              totalPredictionDuration > 0 else {
            return []
        }

        let sampleDeltaTime = totalPredictionDuration / Float(resolvedSampleCount)
        guard sampleDeltaTime > 0 else {
            return []
        }

        var samples: [VehicleTrajectoryPredictionSample] = []
        samples.reserveCapacity(resolvedSampleCount)

        var currentTransform = request.transform
        var elapsedTimeSeconds: Float = 0
        var traveledDistanceMeters: Float = 0

        for _ in 0..<resolvedSampleCount {
            let motionStep = kinematics.advancePoseConstantSpeed(
                from: currentTransform,
                speedMetersPerSecond: request.speedMetersPerSecond,
                steeringRadians: request.steeringRadians,
                deltaTime: sampleDeltaTime
            )
            elapsedTimeSeconds += sampleDeltaTime
            traveledDistanceMeters += abs(motionStep.traveledDistanceMeters)
            currentTransform = motionStep.transform
            samples.append(
                VehicleTrajectoryPredictionSample(
                    transform: currentTransform,
                    elapsedTimeSeconds: elapsedTimeSeconds,
                    distanceMeters: traveledDistanceMeters
                )
            )
        }

        return samples
    }

    private func totalPredictionDuration(
        for request: VehicleTrajectoryPredictionRequest
    ) -> Float? {
        switch request.rangeMode {
        case .fixedTime(let seconds):
            let resolvedSeconds = max(seconds, 0)
            return resolvedSeconds > 0 ? resolvedSeconds : nil
        case .fixedDistance(let meters):
            let resolvedMeters = max(meters, 0)
            let resolvedSpeed = abs(request.speedMetersPerSecond)
            guard resolvedMeters > 0, resolvedSpeed > 0.0001 else {
                return nil
            }
            return resolvedMeters / resolvedSpeed
        }
    }
}
