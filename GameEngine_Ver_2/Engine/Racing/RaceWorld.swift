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

/// Runtime track config mirrors the shared build-time specification instead of
/// inferring race rules back from mesh triangles.
struct RaceTrackConfiguration: Equatable {
    var renderAssetID: RenderMeshAssetID = RenderMeshAssetID(rawValue: "stadium_oval_track")
    var specification: OvalTrackSpecification = .stadiumOval
    var worldTransform: RenderTransform3D = .identity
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
    var playerCar = PlayerCarState()
    var track = RaceTrackConfiguration()
    var session = RaceSessionState()
    var camera = RaceCameraState()
    var hud = RaceHUDState()
}
