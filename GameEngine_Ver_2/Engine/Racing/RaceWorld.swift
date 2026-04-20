import Foundation

enum RacePhase: String, Equatable {
    case ready
    case running
    case finished
}

/// Mutable player-car state owned by the racing engine. Stage 0 keeps this
/// intentionally small so later systems can evolve the data without forcing the
/// renderer to read mutable gameplay state directly.
struct PlayerCarState: Equatable {
    var assetID: RenderMeshAssetID = .lowPolyCar1
    var transform: RenderTransform3D = .identity
    var forwardSpeedMetersPerSecond: Float = 0
    var steeringInput: Float = 0
    var throttleInput: Float = 0
    var brakeInput: Float = 0
    var wheelSpinRadians: Float = 0
    var frontWheelSteeringRadians: Float = 0
}

/// Track-space data cached by projection-related systems. Stage 2 stores the
/// race-rule-facing view of the car separately from the renderer-facing mesh
/// transform so later lap counting, wall constraints, and HUD logic can evolve
/// without depending on scene-assembly details.
struct TrackProjectionState: Equatable {
    var lapProgress: Float = 0
    var distanceAlongLap: Float = 0
    var lateralOffset: Float = 0
    var clampedLateralOffset: Float = 0
    var isOutsideTrackBounds = false
    var segment: OvalTrackSegment = .bottomStraight
    var centerlinePosition: RenderVector3 = .zero
    var worldPosition: RenderVector3 = .zero
    var forward = RenderVector3(x: 1, y: 0, z: 0)
    var outward = RenderVector3(x: 0, y: 0, z: -1)
    var startFinishSignedDistance: Float = 0
    var startFinishLateralOffset: Float = 0
    var startFinishForwardAlignment: Float = 1

    init() {}

    init(pose: RaceTrackPose) {
        lapProgress = pose.progress
        distanceAlongLap = pose.distanceAlongLap
        lateralOffset = pose.laneOffset
        clampedLateralOffset = pose.laneOffset
        segment = pose.segment
        centerlinePosition = pose.centerlinePosition
        worldPosition = pose.worldPosition
        forward = pose.forward
        outward = pose.outward
    }

    init(projection: TrackProjectionResult) {
        lapProgress = projection.pose.progress
        distanceAlongLap = projection.pose.distanceAlongLap
        lateralOffset = projection.rawLateralOffset
        clampedLateralOffset = projection.clampedLateralOffset
        isOutsideTrackBounds = projection.isOutsideTrackBounds
        segment = projection.pose.segment
        centerlinePosition = projection.pose.centerlinePosition
        worldPosition = projection.pose.worldPosition
        forward = projection.pose.forward
        outward = projection.pose.outward
        startFinishSignedDistance = projection.startFinishSignedDistance
        startFinishLateralOffset = projection.startFinishLateralOffset
        startFinishForwardAlignment = projection.startFinishForwardAlignment
    }
}

struct RaceTrackPose: Equatable {
    var progress: Float
    var distanceAlongLap: Float
    var laneOffset: Float
    var segment: OvalTrackSegment
    var centerlinePosition: RenderVector3
    var worldPosition: RenderVector3
    var forward: RenderVector3
    var outward: RenderVector3
    var yawRadians: Float

    var transform: RenderTransform3D {
        RenderTransform3D(
            translation: worldPosition,
            rotationEulerRadians: RenderVector3(x: 0, y: yawRadians, z: 0),
            scale: .one
        )
    }
}

/// Projection result keeps the gameplay-side track-space decomposition separate
/// from the renderer-facing mesh instance. Systems can consume lap progress,
/// gate phase, and off-track state without reverse-engineering world matrices.
struct TrackProjectionResult: Equatable {
    var pose: RaceTrackPose
    var rawLateralOffset: Float
    var clampedLateralOffset: Float
    var isOutsideTrackBounds: Bool
    var startFinishSignedDistance: Float
    var startFinishLateralOffset: Float
    var startFinishForwardAlignment: Float
}

/// Runtime track config mirrors the shared build-time specification instead of
/// inferring race rules back from mesh triangles.
struct RaceTrackConfiguration: Equatable {
    var renderAssetID: RenderMeshAssetID = .stadiumOvalTrack
    var specification: OvalTrackSpecification = .stadiumOval
    var worldTransform: RenderTransform3D = .identity
    var startFinishProgress: Float
    var defaultSpawnProgress: Float
    var defaultSpawnLaneOffset: Float

    init(
        renderAssetID: RenderMeshAssetID = .stadiumOvalTrack,
        specification: OvalTrackSpecification = .stadiumOval,
        worldTransform: RenderTransform3D = .identity,
        startFinishProgress: Float = 0,
        defaultSpawnProgress: Float? = nil,
        defaultSpawnLaneOffset: Float? = nil
    ) {
        self.renderAssetID = renderAssetID
        self.specification = specification
        self.worldTransform = worldTransform
        self.startFinishProgress = specification.normalizedProgress(startFinishProgress)
        self.defaultSpawnProgress = specification.normalizedProgress(
            defaultSpawnProgress ?? specification.spawnProgress
        )
        self.defaultSpawnLaneOffset = specification.clampedLaneOffset(
            defaultSpawnLaneOffset ?? specification.spawnLaneOffset
        )
    }

    func defaultSpawnPose(rideHeight: Float = 0) -> RaceTrackPose {
        pose(
            progress: defaultSpawnProgress,
            laneOffset: defaultSpawnLaneOffset,
            rideHeight: rideHeight
        )
    }

    func startFinishPose(rideHeight: Float = 0) -> RaceTrackPose {
        pose(
            progress: startFinishProgress,
            laneOffset: 0,
            rideHeight: rideHeight
        )
    }

    func pose(
        progress: Float,
        laneOffset: Float,
        rideHeight: Float = 0
    ) -> RaceTrackPose {
        let centerlineSample = specification.centerlineSample(progress: progress)
        let resolvedLaneOffset = specification.clampedLaneOffset(laneOffset)
        let localWorldPosition = centerlineSample.center + (centerlineSample.outward * resolvedLaneOffset)
        let centerlinePosition = worldPoint(from: centerlineSample.center, y: 0)
        let worldPosition = worldPoint(from: localWorldPosition, y: rideHeight)
        let forward = worldDirection(
            from: centerlineSample.tangent,
            fallback: RenderVector3(x: 1, y: 0, z: 0)
        )
        let outward = worldDirection(
            from: centerlineSample.outward,
            fallback: RenderVector3(x: 0, y: 0, z: -1)
        )

        return RaceTrackPose(
            progress: centerlineSample.progress,
            distanceAlongLap: centerlineSample.distanceAlongLap,
            laneOffset: resolvedLaneOffset,
            segment: centerlineSample.segment,
            centerlinePosition: centerlinePosition,
            worldPosition: worldPosition,
            forward: forward,
            outward: outward,
            yawRadians: atan2(-forward.z, forward.x)
        )
    }

    func project(
        worldPosition: RenderVector3,
        forwardHint: RenderVector3? = nil
    ) -> TrackProjectionResult {
        let localPoint = localTrackPoint(from: worldPosition)
        let projectedSample = projectedCenterlineSample(for: localPoint)
        let rawLateralOffset = dot(localPoint - projectedSample.center, projectedSample.outward)
        let clampedLateralOffset = specification.clampedLaneOffset(rawLateralOffset)
        let projectedPose = pose(
            progress: projectedSample.progress,
            laneOffset: clampedLateralOffset,
            rideHeight: localRideHeight(from: worldPosition)
        )

        let startFinishSample = specification.centerlineSample(progress: startFinishProgress)
        let localForward = forwardHint.map(localTrackDirection(from:))
        let defaultGateForward = projectedSample.tangent
        let gateForward = localForward?.normalized(or: defaultGateForward) ?? defaultGateForward
        let startFinishDelta = localPoint - startFinishSample.center

        return TrackProjectionResult(
            pose: projectedPose,
            rawLateralOffset: rawLateralOffset,
            clampedLateralOffset: clampedLateralOffset,
            isOutsideTrackBounds: abs(rawLateralOffset) > specification.halfTrackWidth,
            startFinishSignedDistance: dot(startFinishDelta, startFinishSample.tangent),
            startFinishLateralOffset: dot(startFinishDelta, startFinishSample.outward),
            startFinishForwardAlignment: dot(
                gateForward,
                startFinishSample.tangent
            )
        )
    }

    private func worldPoint(from localPoint: OvalTrackPoint2D, y: Float) -> RenderVector3 {
        let scaledLocal = RenderVector3(
            x: localPoint.x * worldTransform.scale.x,
            y: y * worldTransform.scale.y,
            z: localPoint.z * worldTransform.scale.z
        )
        return worldTransform.translation + rotatedAroundY(
            scaledLocal,
            radians: worldTransform.rotationEulerRadians.y
        )
    }

    private func worldDirection(
        from localDirection: OvalTrackPoint2D,
        fallback: RenderVector3
    ) -> RenderVector3 {
        let scaledLocal = RenderVector3(
            x: localDirection.x * worldTransform.scale.x,
            y: 0,
            z: localDirection.z * worldTransform.scale.z
        )
        return normalizedVector(
            rotatedAroundY(
                scaledLocal,
                radians: worldTransform.rotationEulerRadians.y
            ),
            fallback: fallback
        )
    }

    private func localTrackPoint(from worldPosition: RenderVector3) -> OvalTrackPoint2D {
        let translated = worldPosition - worldTransform.translation
        let local = rotatedAroundY(
            translated,
            radians: -worldTransform.rotationEulerRadians.y
        )

        return OvalTrackPoint2D(
            x: local.x / safeScaleComponent(worldTransform.scale.x),
            z: local.z / safeScaleComponent(worldTransform.scale.z)
        )
    }

    private func localTrackDirection(from worldDirection: RenderVector3) -> OvalTrackPoint2D {
        let local = rotatedAroundY(
            worldDirection,
            radians: -worldTransform.rotationEulerRadians.y
        )

        return OvalTrackPoint2D(
            x: local.x / safeScaleComponent(worldTransform.scale.x),
            z: local.z / safeScaleComponent(worldTransform.scale.z)
        )
    }

    private func localRideHeight(from worldPosition: RenderVector3) -> Float {
        (worldPosition.y - worldTransform.translation.y) / safeScaleComponent(worldTransform.scale.y)
    }

    private func projectedCenterlineSample(for localPoint: OvalTrackPoint2D) -> OvalTrackCenterlineSample {
        let distanceAlongLap = projectedDistanceAlongLap(for: localPoint)
        let progress = distanceAlongLap / max(specification.lapLength, 0.001)
        return specification.centerlineSample(progress: progress)
    }

    private func projectedDistanceAlongLap(for localPoint: OvalTrackPoint2D) -> Float {
        let halfStraightLength = specification.halfStraightLength
        let turnArcLength = Float.pi * specification.turnRadius

        if localPoint.x > halfStraightLength {
            let rightTurnPoint = OvalTrackPoint2D(
                x: localPoint.x - halfStraightLength,
                z: localPoint.z
            )
            let clampedAngle = clamped(
                atan2(rightTurnPoint.z, rightTurnPoint.x),
                min: -Float.pi * 0.5,
                max: Float.pi * 0.5
            )
            let turnProgress = (clampedAngle + (Float.pi * 0.5)) / Float.pi
            return specification.straightLength + (turnProgress * turnArcLength)
        }

        if localPoint.x < -halfStraightLength {
            let leftTurnPoint = OvalTrackPoint2D(
                x: localPoint.x + halfStraightLength,
                z: localPoint.z
            )
            var angle = atan2(leftTurnPoint.z, leftTurnPoint.x)
            if angle < Float.pi * 0.5 {
                angle += Float.pi * 2
            }
            let clampedAngle = clamped(
                angle,
                min: Float.pi * 0.5,
                max: Float.pi * 1.5
            )
            let turnProgress = (clampedAngle - (Float.pi * 0.5)) / Float.pi
            return specification.straightLength
                + turnArcLength
                + specification.straightLength
                + (turnProgress * turnArcLength)
        }

        if localPoint.z >= 0 {
            return specification.straightLength
                + turnArcLength
                + (halfStraightLength - localPoint.x)
        }

        return localPoint.x + halfStraightLength
    }

    private func safeScaleComponent(_ value: Float) -> Float {
        abs(value) > 0.0001 ? value : 1
    }
}

/// Internal debounce state for the start/finish gate. Stage 5 keeps it inside
/// the session so lap counting remains deterministic and later restart logic
/// can reset the full race by resetting the world/session state.
struct StartFinishGateState: Equatable {
    var isArmed = false
    var lastSignedDistance: Float? = nil
}

struct RaceSessionState: Equatable {
    var phase: RacePhase = .ready
    var completedLaps: Int = 0
    var targetLaps: Int = 5
    var elapsedTime: TimeInterval = 0
    var startFinishGate = StartFinishGateState()

    var currentLap: Int {
        let clampedTargetLaps = max(targetLaps, 1)
        if phase == .finished {
            return clampedTargetLaps
        }

        return min(max(completedLaps + 1, 1), clampedTargetLaps)
    }
}

struct RaceCameraState: Equatable {
    var worldFollowOffset = RenderVector3(x: 0, y: 3.4, z: -8.5)
    var targetOffset = RenderVector3(x: 0, y: 1.1, z: 0)
}

struct RaceHUDState: Equatable {
    var showRestartButton = false
}

/// World-side cache for the future trajectory guide. Stage 2 keeps the samples
/// in gameplay state so later scene assembly can translate them without asking
/// the renderer to recalculate prediction from mutable car state.
struct TrajectoryPredictionState: Equatable {
    var samples: [VehicleTrajectoryPredictionSample] = []

    var isVisible: Bool {
        !samples.isEmpty
    }
}

/// The racing engine owns this world as its mutable gameplay state. Systems can
/// extend it over time, while renderers continue consuming only assembled frame
/// snapshots.
struct RaceWorld: Equatable {
    var playerCar: PlayerCarState
    var track: RaceTrackConfiguration
    var trackProjection: TrackProjectionState
    var session: RaceSessionState
    var camera: RaceCameraState
    var hud: RaceHUDState
    var trajectoryPrediction: TrajectoryPredictionState

    init(
        playerCar: PlayerCarState? = nil,
        track: RaceTrackConfiguration = RaceTrackConfiguration(),
        trackProjection: TrackProjectionState? = nil,
        session: RaceSessionState = RaceSessionState(),
        camera: RaceCameraState = RaceCameraState(),
        hud: RaceHUDState = RaceHUDState(),
        trajectoryPrediction: TrajectoryPredictionState = TrajectoryPredictionState()
    ) {
        let spawnPose = track.defaultSpawnPose()
        var resolvedPlayerCar = playerCar ?? PlayerCarState()
        if resolvedPlayerCar.transform == .identity {
            resolvedPlayerCar.transform = spawnPose.transform
        }
        let resolvedTrackProjection = trackProjection ?? TrackProjectionState(
            projection: track.project(
                worldPosition: resolvedPlayerCar.transform.translation,
                forwardHint: forwardVector(from: resolvedPlayerCar.transform)
            )
        )

        self.playerCar = resolvedPlayerCar
        self.track = track
        self.trackProjection = resolvedTrackProjection
        self.session = session
        self.camera = camera
        self.hud = hud
        self.trajectoryPrediction = trajectoryPrediction
    }
}

private func rotatedAroundY(_ vector: RenderVector3, radians: Float) -> RenderVector3 {
    let cosine = cos(radians)
    let sine = sin(radians)
    return RenderVector3(
        x: (vector.x * cosine) + (vector.z * sine),
        y: vector.y,
        z: (-vector.x * sine) + (vector.z * cosine)
    )
}

private func normalizedVector(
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

private func dot(_ lhs: OvalTrackPoint2D, _ rhs: OvalTrackPoint2D) -> Float {
    (lhs.x * rhs.x) + (lhs.z * rhs.z)
}

private func clamped(_ value: Float, min minimum: Float, max maximum: Float) -> Float {
    Swift.min(Swift.max(value, minimum), maximum)
}

private func forwardVector(from transform: RenderTransform3D) -> RenderVector3 {
    let yawRadians = transform.rotationEulerRadians.y
    return RenderVector3(
        x: cos(yawRadians),
        y: 0,
        z: -sin(yawRadians)
    )
}
