import Foundation

/// Predicts a short future path from the current player-car state and caches it
/// on the world so later scene assembly can translate immutable samples into a
/// renderer-facing contract without recomputing gameplay math inside Metal code.
struct TrajectoryPredictionSystem: RacingWorldSystem {
    private let configuration: TrajectoryPredictionConfiguration
    private let predictor: VehicleTrajectoryPredictor

    init(
        configuration: TrajectoryPredictionConfiguration = TrajectoryPredictionConfiguration(),
        predictor: VehicleTrajectoryPredictor = VehicleTrajectoryPredictor()
    ) {
        self.configuration = configuration
        self.predictor = predictor
    }

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard configuration.isEnabled,
              world.session.phase != .finished else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        let resolvedSpeed = world.playerCar.forwardSpeedMetersPerSecond
        guard abs(resolvedSpeed) >= configuration.minimumVisibleSpeedMetersPerSecond,
              configuration.sampleCount > 0 else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        let groundedTransform = groundedTransform(for: world)
        let request = VehicleTrajectoryPredictionRequest(
            transform: groundedTransform,
            speedMetersPerSecond: resolvedSpeed,
            steeringRadians: world.playerCar.frontWheelSteeringRadians,
            rangeMode: configuration.rangeMode,
            sampleCount: configuration.sampleCount
        )
        let predictedSamples = predictor.predict(request: request)
        guard !predictedSamples.isEmpty else {
            world.trajectoryPrediction = TrajectoryPredictionState()
            return
        }

        world.trajectoryPrediction = TrajectoryPredictionState(
            samples: groundedSamples(predictedSamples, groundY: groundedTransform.translation.y)
        )
    }

    private func groundedTransform(for world: RaceWorld) -> RenderTransform3D {
        var groundedTransform = world.playerCar.transform
        groundedTransform.translation.y = resolvedGroundY(for: world)
        return groundedTransform
    }

    private func groundedSamples(
        _ samples: [VehicleTrajectoryPredictionSample],
        groundY: Float
    ) -> [VehicleTrajectoryPredictionSample] {
        samples.map { sample in
            var groundedSample = sample
            groundedSample.transform.translation.y = groundY
            return groundedSample
        }
    }

    private func resolvedGroundY(for world: RaceWorld) -> Float {
        let projectedGroundY = world.trackProjection.worldPosition.y
        if projectedGroundY.isFinite {
            return projectedGroundY
        }

        return world.track.worldTransform.translation.y
    }
}
