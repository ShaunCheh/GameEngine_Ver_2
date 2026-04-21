import Foundation

struct RenderTransform2D: Equatable {
    var translationX: Float = 0
    var translationY: Float = 0
    var rotationRadians: Float = 0
    var scaleX: Float = 1
    var scaleY: Float = 1

    static let identity = RenderTransform2D()
}

struct RenderClearColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    static let black = RenderClearColor(red: 0, green: 0, blue: 0, alpha: 1)
}

/// Lightweight 3D vector used by the render snapshot contract.
/// Stage 2 keeps the scene description renderer-agnostic so later Metal work
/// can evolve without forcing gameplay code to traffic in engine internals.
struct RenderVector3: Equatable {
    var x: Float
    var y: Float
    var z: Float

    static let zero = RenderVector3(x: 0, y: 0, z: 0)
    static let one = RenderVector3(x: 1, y: 1, z: 1)
    static let unitY = RenderVector3(x: 0, y: 1, z: 0)

    static func + (lhs: RenderVector3, rhs: RenderVector3) -> RenderVector3 {
        RenderVector3(
            x: lhs.x + rhs.x,
            y: lhs.y + rhs.y,
            z: lhs.z + rhs.z
        )
    }

    static func - (lhs: RenderVector3, rhs: RenderVector3) -> RenderVector3 {
        RenderVector3(
            x: lhs.x - rhs.x,
            y: lhs.y - rhs.y,
            z: lhs.z - rhs.z
        )
    }
}

/// Expresses scene-instance placement without binding the engine to Metal math
/// types. Future vehicle, track, and replay actors should keep publishing world
/// placement through this contract rather than through renderer-owned buffers.
enum RenderTransformRotationOrder3D: Equatable {
    case zThenYThenX
    case yThenZThenX
}

struct RenderTransform3D: Equatable {
    var translation: RenderVector3 = .zero
    var rotationEulerRadians: RenderVector3 = .zero
    var rotationOrder: RenderTransformRotationOrder3D = .zThenYThenX
    var scale: RenderVector3 = .one

    static let identity = RenderTransform3D()
}

/// Minimal camera description for the first 3D scene contract.
/// It is intentionally "look-at" based so preview and racing engines can share
/// a stable snapshot shape before the Metal renderer grows a full camera stack.
struct RenderCamera3D: Equatable {
    var position: RenderVector3
    var target: RenderVector3
    var up: RenderVector3 = .unitY
    var verticalFieldOfViewRadians: Float = .pi / 4
    var nearZ: Float = 0.1
    var farZ: Float = 100
}

/// Stable runtime-facing identifier for build-generated mesh assets.
/// The renderer resolves this ID through the asset catalog instead of reading
/// authoring formats such as OBJ directly at frame time.
struct RenderMeshAssetID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let lowPolyCar1 = RenderMeshAssetID(rawValue: "low_poly_car_1")
    static let stadiumOvalTrack = RenderMeshAssetID(rawValue: "stadium_oval_track")
}

/// Optional per-instance override seam reserved for later stages such as wheel
/// masking, damage states, and material tweaks. Stage 2 keeps it small but
/// plants the correct contract now so the full racing engine does not need a
/// second scene description type later.
struct RenderMeshSubmeshOverride: Equatable {
    var submeshID: String
    var isHidden: Bool = false
}

/// Optional object-local override seam reserved for later stages such as wheel
/// spin, front-wheel steering, detachable damage pieces, and collision-shape
/// debugging. The renderer applies these as local transforms around imported
/// object pivots so gameplay can evolve vehicle articulation without learning
/// about Metal buffers or shader uniform layouts.
struct RenderMeshObjectOverride: Equatable {
    var objectID: String
    var transform: RenderTransform3D = .identity
    var isHidden: Bool = false
}

/// Scene-level reference to a build-generated mesh asset.
/// Stage 2 intentionally ships asset IDs plus transforms instead of raw mesh
/// data so future multi-car scenes can reuse the same imported resources. Stage
/// 6 keeps the instance contract generic enough for later `RacingGameEngine`
/// work to animate wheel / suspension object hierarchies without introducing a
/// second renderer-facing scene shape.
struct RenderMeshInstance: Equatable {
    var assetID: RenderMeshAssetID
    var transform: RenderTransform3D = .identity
    var objectOverrides: [RenderMeshObjectOverride] = []
    var submeshOverrides: [RenderMeshSubmeshOverride] = []
}

struct RenderTriangleVertex: Equatable {
    var x: Float
    var y: Float
}

struct RenderTriangleColor: Equatable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    static let accent = RenderTriangleColor(
        red: 0.98,
        green: 0.84,
        blue: 0.28,
        alpha: 1
    )

    var simdValue: SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity
    var color: RenderTriangleColor = .accent

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ]
    )
}

/// Normalized safe-area rectangle used by dedicated overlay contracts such as
/// the stage-6 race HUD. Keeping this renderer-facing avoids hard-wiring
/// UIKit/AppKit geometry into engine state while still letting input and Metal
/// paths agree on hit-testable overlay placement.
struct RenderNormalizedRect: Equatable {
    var x: Float
    var y: Float
    var width: Float
    var height: Float
}

/// Dedicated restart-button contract for the first race HUD. Stage 6 keeps it
/// purpose-built instead of routing restart semantics through virtual controls
/// or inventing a fully generic widget system before the gameplay loop exists.
struct RenderRaceHUDRestartButton: Equatable {
    var normalizedSafeAreaFrame: RenderNormalizedRect
}

/// Minimal race-HUD payload published by the racing engine. Stage 6 limits the
/// contract to lap count, elapsed time, and an optional restart button so both
/// overlay rendering and overlay input can evolve without polluting scene mesh
/// data or virtual-control semantics.
struct RenderRaceHUDSnapshot: Equatable {
    var currentLap: Int
    var targetLaps: Int
    var elapsedTime: TimeInterval
    var restartButton: RenderRaceHUDRestartButton? = nil
}

/// Minimal steering-indicator payload published by the racing engine. Stage 0
/// keeps this as the temporary steering slice of a future unified driving-input
/// HUD so raceHUD, virtual-controls presentation, and 3D scene contracts can
/// stay untouched until the broader migration is ready.
struct RenderSteeringIndicatorSnapshot: Equatable {
    var steeringInput: Float
}

/// Render-facing style choice for the future ground trajectory guide. The
/// gameplay layer keeps range policy (time vs distance) to itself and only
/// hands the renderer the resolved visual mode plus width it should draw.
enum RenderPredictedTrajectoryStyle: Equatable {
    case centerLine(widthMeters: Float)
    case ribbon(widthMeters: Float)
}

/// One immutable point along the predicted future path. Stage 3 carries world
/// position plus forward direction so later scene pipelines can generate line or
/// ribbon geometry without re-reading mutable gameplay state.
struct RenderPredictedTrajectorySample: Equatable {
    var worldPosition: RenderVector3
    var forward: RenderVector3
    var normalizedAge: Float
}

/// Dedicated scene-space prediction payload published by the racing engine.
/// Stage 3 keeps it separate from mesh instances so dynamic future-path guides
/// can evolve without pretending to be imported mesh assets.
struct RenderPredictedTrajectorySnapshot: Equatable {
    var samples: [RenderPredictedTrajectorySample]
    var style: RenderPredictedTrajectoryStyle
    var groundOffsetMeters: Float
}

/// Immutable scene data handed from the engine to renderers after simulation
/// has completed for the frame. Stage 2 upgrades this seam to carry a formal
/// 3D scene contract while retaining a temporary triangle fallback so the
/// pre-mesh renderer path can keep compiling until Stage 3 replaces it.
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black

    /// Primary scene camera for mesh-based rendering paths.
    /// Preview and racing engines should publish their camera state here so the
    /// renderer can evolve independently from gameplay simulation.
    var camera: RenderCamera3D? = nil

    /// Imported mesh instances that should appear in the scene this frame.
    /// The snapshot carries only asset IDs and transforms; actual GPU resources
    /// remain renderer-owned and come from the asset catalog / asset store path.
    var meshInstances: [RenderMeshInstance] = []

    /// Dedicated race-HUD payload consumed by overlay renderers and overlay
    /// input systems. This stays separate from mesh scene data so gameplay HUD
    /// semantics can evolve without dragging 2D overlay details into the 3D
    /// scene contract.
    var raceHUD: RenderRaceHUDSnapshot? = nil

    /// Dedicated steering-indicator payload consumed by the current overlay
    /// renderer. Stage 0 intentionally keeps this separate from raceHUD so the
    /// upcoming driving-input HUD migration can add throttle semantics without
    /// perturbing unrelated overlay or scene contracts first.
    var steeringIndicator: RenderSteeringIndicatorSnapshot? = nil

    /// Dedicated future-trajectory payload consumed by a later scene-space
    /// pipeline. This stays renderer-facing and immutable so Metal code does
    /// not need to recompute prediction from gameplay state every frame.
    var predictedTrajectory: RenderPredictedTrajectorySnapshot? = nil

    /// Legacy compatibility fallback consumed by the current triangle pipeline.
    /// Stage 3 removes this from the active rendering path once mesh rendering
    /// is live, but it stays for now to avoid breaking the known-good demo.
    var triangle: RenderTrianglePrimitive? = nil
}
