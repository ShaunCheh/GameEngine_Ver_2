import Foundation

struct OvalTrackPoint2D: Equatable {
    var x: Float
    var z: Float

    static let zero = OvalTrackPoint2D(x: 0, z: 0)

    static func + (lhs: OvalTrackPoint2D, rhs: OvalTrackPoint2D) -> OvalTrackPoint2D {
        OvalTrackPoint2D(x: lhs.x + rhs.x, z: lhs.z + rhs.z)
    }

    static func - (lhs: OvalTrackPoint2D, rhs: OvalTrackPoint2D) -> OvalTrackPoint2D {
        OvalTrackPoint2D(x: lhs.x - rhs.x, z: lhs.z - rhs.z)
    }

    static func * (lhs: OvalTrackPoint2D, rhs: Float) -> OvalTrackPoint2D {
        OvalTrackPoint2D(x: lhs.x * rhs, z: lhs.z * rhs)
    }

    var length: Float {
        sqrt((x * x) + (z * z))
    }

    func normalized(or fallback: OvalTrackPoint2D) -> OvalTrackPoint2D {
        let magnitude = length
        guard magnitude > 0.0001 else {
            return fallback
        }

        return OvalTrackPoint2D(
            x: x / magnitude,
            z: z / magnitude
        )
    }
}

enum OvalTrackSegment: String, Equatable {
    case bottomStraight
    case rightTurn
    case topStraight
    case leftTurn
}

struct OvalTrackCenterlineSample: Equatable {
    var progress: Float
    var distanceAlongLap: Float
    var segment: OvalTrackSegment
    var center: OvalTrackPoint2D
    var tangent: OvalTrackPoint2D
    var outward: OvalTrackPoint2D
}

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

    func normalizedProgress(_ progress: Float) -> Float {
        var wrapped = progress.truncatingRemainder(dividingBy: 1)
        if wrapped < 0 {
            wrapped += 1
        }
        return wrapped
    }

    func clampedLaneOffset(_ laneOffset: Float) -> Float {
        min(max(laneOffset, -halfTrackWidth), halfTrackWidth)
    }

    /// Runtime projection logic and the build-time OBJ generator should both
    /// sample the oval from this shared math so the gameplay rules never have to
    /// reverse-engineer the rendered mesh.
    func centerlineSample(progress: Float) -> OvalTrackCenterlineSample {
        let normalizedProgress = normalizedProgress(progress)
        let distanceAlongLap = normalizedProgress * lapLength
        return centerlineSample(
            distanceAlongLap: distanceAlongLap,
            progress: normalizedProgress
        )
    }

    /// Uses the exact same segment math for build-time mesh generation and
    /// runtime track projection. That keeps the visual asset and the race rules
    /// on one geometry definition instead of two drifting implementations.
    func generatedMeshCenterlineSamples() -> [OvalTrackCenterlineSample] {
        let targetEdgeLength = min(max(trackWidth * 0.16, 0.75), 1.25)
        let straightSegments = max(Int(ceil(straightLength / targetEdgeLength)), 12)
        let arcLength = Float.pi * turnRadius
        let arcSegments = max(Int(ceil(arcLength / targetEdgeLength)), 24)
        let safeLapLength = max(lapLength, 0.001)

        var distancesAlongLap: [Float] = []
        distancesAlongLap.reserveCapacity((straightSegments * 2) + (arcSegments * 2))

        for index in 0..<straightSegments {
            distancesAlongLap.append(
                (Float(index) / Float(straightSegments)) * straightLength
            )
        }

        for index in 0..<arcSegments {
            distancesAlongLap.append(
                straightLength + ((Float(index) / Float(arcSegments)) * arcLength)
            )
        }

        let secondStraightStart = straightLength + arcLength
        for index in 0..<straightSegments {
            distancesAlongLap.append(
                secondStraightStart + ((Float(index) / Float(straightSegments)) * straightLength)
            )
        }

        let secondArcStart = secondStraightStart + straightLength
        for index in 0..<arcSegments {
            distancesAlongLap.append(
                secondArcStart + ((Float(index) / Float(arcSegments)) * arcLength)
            )
        }

        return distancesAlongLap.map { distanceAlongLap in
            let wrappedDistance = normalizedDistanceAlongLap(distanceAlongLap)
            return centerlineSample(
                distanceAlongLap: wrappedDistance,
                progress: wrappedDistance / safeLapLength
            )
        }
    }

    private func normalizedDistanceAlongLap(_ distanceAlongLap: Float) -> Float {
        let safeLapLength = max(lapLength, 0.001)
        var wrappedDistance = distanceAlongLap.truncatingRemainder(dividingBy: safeLapLength)
        if wrappedDistance < 0 {
            wrappedDistance += safeLapLength
        }
        return wrappedDistance
    }

    private func centerlineSample(
        distanceAlongLap: Float,
        progress: Float
    ) -> OvalTrackCenterlineSample {
        let normalizedDistanceAlongLap = normalizedDistanceAlongLap(distanceAlongLap)
        let bottomStraightLength = straightLength
        let turnArcLength = Float.pi * turnRadius
        let topStraightStart = bottomStraightLength + turnArcLength
        let leftTurnStart = topStraightStart + straightLength

        if normalizedDistanceAlongLap < bottomStraightLength {
            return OvalTrackCenterlineSample(
                progress: progress,
                distanceAlongLap: normalizedDistanceAlongLap,
                segment: .bottomStraight,
                center: OvalTrackPoint2D(
                    x: -halfStraightLength + normalizedDistanceAlongLap,
                    z: -turnRadius
                ),
                tangent: OvalTrackPoint2D(x: 1, z: 0),
                outward: OvalTrackPoint2D(x: 0, z: -1)
            )
        }

        if normalizedDistanceAlongLap < topStraightStart {
            let localDistance = normalizedDistanceAlongLap - bottomStraightLength
            let angle = (-Float.pi * 0.5) + ((localDistance / turnArcLength) * Float.pi)
            return OvalTrackCenterlineSample(
                progress: progress,
                distanceAlongLap: normalizedDistanceAlongLap,
                segment: .rightTurn,
                center: OvalTrackPoint2D(
                    x: halfStraightLength + (cos(angle) * turnRadius),
                    z: sin(angle) * turnRadius
                ),
                tangent: OvalTrackPoint2D(
                    x: -sin(angle),
                    z: cos(angle)
                ).normalized(or: OvalTrackPoint2D(x: 1, z: 0)),
                outward: OvalTrackPoint2D(
                    x: cos(angle),
                    z: sin(angle)
                ).normalized(or: OvalTrackPoint2D(x: 0, z: 1))
            )
        }

        if normalizedDistanceAlongLap < leftTurnStart {
            let localDistance = normalizedDistanceAlongLap - topStraightStart
            return OvalTrackCenterlineSample(
                progress: progress,
                distanceAlongLap: normalizedDistanceAlongLap,
                segment: .topStraight,
                center: OvalTrackPoint2D(
                    x: halfStraightLength - localDistance,
                    z: turnRadius
                ),
                tangent: OvalTrackPoint2D(x: -1, z: 0),
                outward: OvalTrackPoint2D(x: 0, z: 1)
            )
        }

        let localDistance = normalizedDistanceAlongLap - leftTurnStart
        let angle = (Float.pi * 0.5) + ((localDistance / turnArcLength) * Float.pi)
        return OvalTrackCenterlineSample(
            progress: progress,
            distanceAlongLap: normalizedDistanceAlongLap,
            segment: .leftTurn,
            center: OvalTrackPoint2D(
                x: -halfStraightLength + (cos(angle) * turnRadius),
                z: sin(angle) * turnRadius
            ),
            tangent: OvalTrackPoint2D(
                x: -sin(angle),
                z: cos(angle)
            ).normalized(or: OvalTrackPoint2D(x: -1, z: 0)),
            outward: OvalTrackPoint2D(
                x: cos(angle),
                z: sin(angle)
            ).normalized(or: OvalTrackPoint2D(x: 0, z: -1))
        )
    }
}
