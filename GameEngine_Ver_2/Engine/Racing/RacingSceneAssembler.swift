import Foundation

/// Translates immutable racing-world state into the renderer-facing scene
/// contract. Stage 0 keeps this assembly step separate so later systems can
/// grow independently from the render snapshot layout.
struct RacingSceneAssembler {
    private struct DrivingInputHUDInputs: Equatable {
        var steeringInput: Float
        var throttleInput: Float
    }

    var clearColor = RenderClearColor(
        red: 0.07,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    )
    private let playerVehicleAssetID: RenderMeshAssetID
    private let playerVehicleLayout: VehicleMeshLayout?
    private let trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.07,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        playerVehicleAssetID: RenderMeshAssetID = .lowPolyCar1,
        assetCatalog: MeshAssetCatalog? = nil,
        trajectoryPredictionConfiguration: TrajectoryPredictionConfiguration = TrajectoryPredictionConfiguration()
    ) {
        self.clearColor = clearColor
        self.playerVehicleAssetID = playerVehicleAssetID
        self.playerVehicleLayout = VehicleMeshLayout.resolve(
            for: playerVehicleAssetID,
            using: assetCatalog
        )
        self.trajectoryPredictionConfiguration = trajectoryPredictionConfiguration
    }

    func makeRenderFrameSnapshot(from world: RaceWorld) -> RenderFrameSnapshot {
        let carPosition = world.playerCar.transform.translation
        let vehicleLayout = resolvedPlayerVehicleLayout(for: world.playerCar.assetID)
        let camera = RenderCamera3D(
            position: carPosition + world.camera.worldFollowOffset,
            target: carPosition + world.camera.targetOffset,
            up: .unitY,
            verticalFieldOfViewRadians: .pi / 4,
            nearZ: 0.1,
            farZ: 120
        )

        return RenderFrameSnapshot(
            clearColor: clearColor,
            camera: camera,
            meshInstances: [
                RenderMeshInstance(
                    assetID: world.track.renderAssetID,
                    transform: world.track.worldTransform,
                    objectOverrides: [],
                    submeshOverrides: []
                ),
                RenderMeshInstance(
                    assetID: world.playerCar.assetID,
                    transform: playerVehicleTransform(for: world.playerCar, layout: vehicleLayout),
                    objectOverrides: playerVehicleObjectOverrides(for: world.playerCar, layout: vehicleLayout),
                    submeshOverrides: []
                )
            ],
            raceHUD: raceHUDSnapshot(from: world),
            drivingInputHUD: drivingInputHUDSnapshot(from: world),
            predictedTrajectory: predictedTrajectorySnapshot(from: world),
            triangle: nil
        )
    }

    private func resolvedPlayerVehicleLayout(for assetID: RenderMeshAssetID) -> VehicleMeshLayout? {
        if assetID == playerVehicleAssetID {
            return playerVehicleLayout
        }

        return VehicleMeshLayout.fallback(for: assetID)
    }

    private func playerVehicleTransform(
        for playerCar: PlayerCarState,
        layout: VehicleMeshLayout?
    ) -> RenderTransform3D {
        layout?.orientedTransform(from: playerCar.transform) ?? playerCar.transform
    }

    private func playerVehicleObjectOverrides(
        for playerCar: PlayerCarState,
        layout: VehicleMeshLayout?
    ) -> [RenderMeshObjectOverride] {
        return layout?.objectOverrides(
            wheelSpinRadians: playerCar.wheelSpinRadians,
            frontWheelSteeringRadians: playerCar.frontWheelSteeringRadians
        ) ?? []
    }

    private func raceHUDSnapshot(from world: RaceWorld) -> RenderRaceHUDSnapshot {
        RenderRaceHUDSnapshot(
            currentLap: world.session.currentLap,
            targetLaps: world.session.targetLaps,
            elapsedTime: world.session.elapsedTime,
            restartButton: world.hud.showRestartButton
                ? RenderRaceHUDRestartButton(
                    normalizedSafeAreaFrame: RenderNormalizedRect(
                        x: 0.33,
                        y: 0.30,
                        width: 0.34,
                        height: 0.11
                    )
                )
                : nil
        )
    }

    private func drivingInputHUDSnapshot(from world: RaceWorld) -> RenderDrivingInputHUDSnapshot {
        let inputs = drivingInputHUDInputs(from: world)
        return RenderDrivingInputHUDSnapshot(
            steeringInput: inputs.steeringInput,
            throttleInput: inputs.throttleInput
        )
    }

    private func drivingInputHUDInputs(from world: RaceWorld) -> DrivingInputHUDInputs {
        DrivingInputHUDInputs(
            steeringInput: clampedSteeringInput(world.playerCar.steeringInput),
            throttleInput: clampedUnitInput(world.playerCar.throttleInput)
        )
    }

    private func predictedTrajectorySnapshot(
        from world: RaceWorld
    ) -> RenderPredictedTrajectorySnapshot? {
        guard trajectoryPredictionConfiguration.isEnabled,
              world.trajectoryPrediction.isVisible else {
            return nil
        }

        let samples = renderPredictedTrajectorySamples(from: world.trajectoryPrediction.samples)
        guard !samples.isEmpty else {
            return nil
        }

        return RenderPredictedTrajectorySnapshot(
            samples: samples,
            style: renderPredictedTrajectoryStyle(
                from: trajectoryPredictionConfiguration.displayStyle
            ),
            groundOffsetMeters: max(trajectoryPredictionConfiguration.groundOffsetMeters, 0)
        )
    }

    private func renderPredictedTrajectorySamples(
        from worldSamples: [VehicleTrajectoryPredictionSample]
    ) -> [RenderPredictedTrajectorySample] {
        guard !worldSamples.isEmpty else {
            return []
        }

        let totalElapsedTimeSeconds = max(worldSamples.last?.elapsedTimeSeconds ?? 0, 0)
        let lastSampleIndex = max(worldSamples.count - 1, 0)

        return worldSamples.enumerated().map { index, sample in
            RenderPredictedTrajectorySample(
                worldPosition: sample.transform.translation,
                forward: predictedTrajectoryForwardVector(from: sample.transform),
                normalizedAge: normalizedTrajectoryAge(
                    for: sample,
                    sampleIndex: index,
                    lastSampleIndex: lastSampleIndex,
                    totalElapsedTimeSeconds: totalElapsedTimeSeconds
                )
            )
        }
    }

    private func renderPredictedTrajectoryStyle(
        from displayStyle: TrajectoryPredictionDisplayStyle
    ) -> RenderPredictedTrajectoryStyle {
        switch displayStyle {
        case .centerLine(let widthMeters):
            return .centerLine(widthMeters: max(widthMeters, 0.01))
        case .ribbon(let widthMeters):
            return .ribbon(widthMeters: max(widthMeters, 0.01))
        }
    }

    private func normalizedTrajectoryAge(
        for sample: VehicleTrajectoryPredictionSample,
        sampleIndex: Int,
        lastSampleIndex: Int,
        totalElapsedTimeSeconds: Float
    ) -> Float {
        if totalElapsedTimeSeconds > 0 {
            return clampedUnitValue(sample.elapsedTimeSeconds / totalElapsedTimeSeconds)
        }

        guard lastSampleIndex > 0 else {
            return 1
        }

        return clampedUnitValue(Float(sampleIndex) / Float(lastSampleIndex))
    }

    private func predictedTrajectoryForwardVector(
        from transform: RenderTransform3D
    ) -> RenderVector3 {
        let yawRadians = transform.rotationEulerRadians.y
        return RenderVector3(
            x: cos(yawRadians),
            y: 0,
            z: -sin(yawRadians)
        )
    }

    private func clampedSteeringInput(_ value: Float) -> Float {
        Swift.min(Swift.max(value, -1), 1)
    }

    private func clampedUnitInput(_ value: Float) -> Float {
        Swift.min(Swift.max(value, 0), 1)
    }

    private func clampedUnitValue(_ value: Float) -> Float {
        Swift.min(Swift.max(value, 0), 1)
    }
}
