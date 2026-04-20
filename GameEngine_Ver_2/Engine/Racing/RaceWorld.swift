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
    var segment: OvalTrackSegment = .bottomStraight
    var centerlinePosition: RenderVector3 = .zero
    var forward = RenderVector3(x: 1, y: 0, z: 0)
    var outward = RenderVector3(x: 0, y: 0, z: -1)

    init() {}

    init(pose: RaceTrackPose) {
        lapProgress = pose.progress
        distanceAlongLap = pose.distanceAlongLap
        lateralOffset = pose.laneOffset
        segment = pose.segment
        centerlinePosition = pose.centerlinePosition
        forward = pose.forward
        outward = pose.outward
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
}

struct RaceSessionState: Equatable {
    var phase: RacePhase = .ready
    var completedLaps: Int = 0
    var targetLaps: Int = 5
    var elapsedTime: TimeInterval = 0
}

struct RaceCameraState: Equatable {
    var worldFollowOffset = RenderVector3(x: 0, y: 3.4, z: -8.5)
    var targetOffset = RenderVector3(x: 0, y: 1.1, z: 0)
}

struct RaceHUDState: Equatable {
    var showRestartButton = false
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

    init(
        playerCar: PlayerCarState? = nil,
        track: RaceTrackConfiguration = RaceTrackConfiguration(),
        trackProjection: TrackProjectionState? = nil,
        session: RaceSessionState = RaceSessionState(),
        camera: RaceCameraState = RaceCameraState(),
        hud: RaceHUDState = RaceHUDState()
    ) {
        let spawnPose = track.defaultSpawnPose()
        var resolvedPlayerCar = playerCar ?? PlayerCarState()
        if resolvedPlayerCar.transform == .identity {
            resolvedPlayerCar.transform = spawnPose.transform
        }

        self.playerCar = resolvedPlayerCar
        self.track = track
        self.trackProjection = trackProjection ?? TrackProjectionState(pose: spawnPose)
        self.session = session
        self.camera = camera
        self.hud = hud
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
