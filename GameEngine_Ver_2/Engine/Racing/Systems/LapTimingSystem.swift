import Foundation

/// Owns race-clock accumulation behind a dedicated system seam. Stage 2 only
/// advances elapsed time while the session is marked running; Stage 5 will add
/// lap counting and start/finish gate debouncing on top of the same contract.
struct LapTimingSystem: RacingWorldSystem {
    private let gateRearmDistance: Float = 1.2
    private let gateForwardAlignmentThreshold: Float = 0.55
    private let gateLateralPadding: Float = 0.75

    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase == .running else {
            return
        }

        let deltaTime = max(context.deltaTime, 0)
        let targetLaps = max(world.session.targetLaps, 1)
        let gateSample = startFinishGateSample(
            from: world.trackProjection,
            track: world.track
        )

        if gateSample.isValidForLapCounting,
           gateSample.signedDistance <= -gateRearmDistance {
            world.session.startFinishGate.isArmed = true
        }

        let completedLapThisFrame = didCompleteLap(
            session: world.session,
            gateSample: gateSample
        )
        if completedLapThisFrame,
           world.session.completedLaps + 1 >= targetLaps {
            let crossingAlpha = estimatedCrossingAlpha(
                previousSignedDistance: world.session.startFinishGate.lastSignedDistance,
                currentSignedDistance: gateSample.signedDistance
            )
            world.session.elapsedTime += deltaTime * crossingAlpha
        } else {
            world.session.elapsedTime += deltaTime
        }

        if completedLapThisFrame {
            world.session.completedLaps += 1
            world.session.startFinishGate.isArmed = false
        }

        world.session.startFinishGate.lastSignedDistance =
            gateSample.isValidForLapCounting ? gateSample.signedDistance : nil
    }
}

private struct StartFinishGateSample {
    var signedDistance: Float
    var isValidForLapCounting: Bool
}

private extension LapTimingSystem {
    func startFinishGateSample(
        from trackProjection: TrackProjectionState,
        track: RaceTrackConfiguration
    ) -> StartFinishGateSample {
        let gateHalfWidth = track.specification.halfTrackWidth + gateLateralPadding
        let isValidForLapCounting =
            abs(trackProjection.startFinishLateralOffset) <= gateHalfWidth
            && trackProjection.startFinishForwardAlignment >= gateForwardAlignmentThreshold

        return StartFinishGateSample(
            signedDistance: trackProjection.startFinishSignedDistance,
            isValidForLapCounting: isValidForLapCounting
        )
    }

    func didCompleteLap(
        session: RaceSessionState,
        gateSample: StartFinishGateSample
    ) -> Bool {
        guard gateSample.isValidForLapCounting,
              session.startFinishGate.isArmed,
              let previousSignedDistance = session.startFinishGate.lastSignedDistance else {
            return false
        }

        return previousSignedDistance < 0 && gateSample.signedDistance >= 0
    }

    func estimatedCrossingAlpha(
        previousSignedDistance: Float?,
        currentSignedDistance: Float
    ) -> TimeInterval {
        guard let previousSignedDistance,
              previousSignedDistance < 0,
              currentSignedDistance >= 0 else {
            return 1
        }

        let denominator = currentSignedDistance - previousSignedDistance
        guard abs(denominator) > 0.0001 else {
            return 1
        }

        let alpha = -previousSignedDistance / denominator
        return TimeInterval(Swift.min(Swift.max(alpha, 0), 1))
    }
}
