import Foundation

/// High-level overlay actions resolved before engine update. Stage 6 keeps this
/// intentionally tiny so restart input can travel from overlay hit testing into
/// `RacingGameEngine` without reusing virtual-controls semantics.
struct RaceOverlayActions: Equatable {
    var restartRequested = false

    static let none = RaceOverlayActions()

    mutating func formUnion(_ other: RaceOverlayActions) {
        restartRequested = restartRequested || other.restartRequested
    }
}
