import Foundation

/// Freezes the gameplay-side trajectory presentation choice before any scene
/// contract or Metal pipeline ships. Stage 0 keeps this purely code-driven so
/// the feature can evolve without leaking temporary toggles into HUD, controls,
/// or platform settings UI.
enum TrajectoryPredictionDisplayStyle: Equatable {
    case centerLine(widthMeters: Float)
    case ribbon(widthMeters: Float)
}

/// Owns how far ahead the gameplay layer asks the predictor to sample. The
/// renderer should only consume already-resolved samples rather than learning
/// about "0.8 seconds" vs "12 meters" policy directly.
enum TrajectoryPredictionRangeMode: Equatable {
    case fixedTime(seconds: Float)
    case fixedDistance(meters: Float)
}

/// Single source of truth for the first trajectory-prediction rollout. Later
/// stages will thread this into both the prediction system and scene assembler
/// so behavior and rendering continue to share one code-level configuration.
struct TrajectoryPredictionConfiguration: Equatable {
    var isEnabled: Bool = true
    var displayStyle: TrajectoryPredictionDisplayStyle = .centerLine(widthMeters: 0.18)
    var rangeMode: TrajectoryPredictionRangeMode = .fixedTime(seconds: 0.8)
    var sampleCount: Int = 20
    var groundOffsetMeters: Float = 0.03
    var minimumVisibleSpeedMetersPerSecond: Float = 0.75
}
