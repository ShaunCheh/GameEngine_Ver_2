import Foundation

/// Shared oval-track parameters used by both the build-time generator and the
/// runtime racing world. Stage 0 freezes this as the single source of truth so
/// later mesh generation and lap-count logic do not drift apart.
struct OvalTrackSpecification: Equatable {
    var straightLength: Float
    var turnRadius: Float
    var trackWidth: Float
    var surfaceThickness: Float
    var curbWidth: Float
    var wallPadding: Float
    var spawnProgress: Float
    var spawnLaneOffset: Float

    static let stadiumOval = OvalTrackSpecification(
        straightLength: 28,
        turnRadius: 18,
        trackWidth: 8,
        surfaceThickness: 0.25,
        curbWidth: 0.4,
        wallPadding: 1.5,
        spawnProgress: 0.02,
        spawnLaneOffset: 0
    )

    var lapLength: Float {
        (straightLength * 2) + (2 * Float.pi * turnRadius)
    }

    var halfStraightLength: Float {
        straightLength * 0.5
    }

    var halfTrackWidth: Float {
        trackWidth * 0.5
    }

    var innerTurnRadius: Float {
        max(turnRadius - halfTrackWidth, 0.1)
    }

    var outerTurnRadius: Float {
        turnRadius + halfTrackWidth
    }
}
