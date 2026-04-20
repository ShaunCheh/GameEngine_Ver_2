import CoreGraphics
import Foundation

@MainActor
/// Resolves the dedicated race-HUD button into higher-level overlay actions
/// before the engine updates. The system caches the previous frame's HUD
/// snapshot so overlay hit testing stays decoupled from engine state and the
/// same touches can be removed from gameplay input.
final class RaceHUDInputSystem: RuntimeFrameInputConsumer, RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    private var previousRaceHUD: RenderRaceHUDSnapshot?
    private var capturedTouchIDs: Set<Int> = []

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        var actions = RaceOverlayActions.none
        var consumedTouchIDs = persistedConsumedTouchIDs(in: context.gameplayInput)

        if let previousRaceHUD,
           let presentation = context.presentation,
           let layout = RaceHUDLayoutResolver.resolve(hud: previousRaceHUD, presentation: presentation),
           let restartButtonFrame = layout.restartButtonFrame {
            for touch in context.gameplayInput.touchesBeganThisFrame.sorted(by: { $0.id < $1.id }) {
                guard restartButtonFrame.contains(touch.location) else {
                    continue
                }

                capturedTouchIDs.insert(touch.id)
                consumedTouchIDs.insert(touch.id)
                actions.restartRequested = true
            }
        }

        pruneCapturedTouches(using: context.gameplayInput)
        context.raceOverlayActions.formUnion(actions)
        context.gameplayInput = filteredInputFrame(
            from: context.gameplayInput,
            excludingTouchIDs: consumedTouchIDs
        )
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        previousRaceHUD = context.renderFrameSnapshot?.raceHUD
    }

    func invalidatePendingFrame() {
        previousRaceHUD = nil
        capturedTouchIDs.removeAll(keepingCapacity: true)
    }

    private func persistedConsumedTouchIDs(in inputFrame: InputFrame) -> Set<Int> {
        var consumedTouchIDs: Set<Int> = []

        for touch in inputFrame.activeTouches where capturedTouchIDs.contains(touch.id) {
            consumedTouchIDs.insert(touch.id)
        }
        for touch in inputFrame.touchesBeganThisFrame where capturedTouchIDs.contains(touch.id) {
            consumedTouchIDs.insert(touch.id)
        }
        for touch in inputFrame.touchesMovedThisFrame where capturedTouchIDs.contains(touch.id) {
            consumedTouchIDs.insert(touch.id)
        }
        for touch in inputFrame.touchesEndedThisFrame where capturedTouchIDs.contains(touch.id) {
            consumedTouchIDs.insert(touch.id)
        }
        for touch in inputFrame.touchesCancelledThisFrame where capturedTouchIDs.contains(touch.id) {
            consumedTouchIDs.insert(touch.id)
        }

        return consumedTouchIDs
    }

    private func pruneCapturedTouches(using inputFrame: InputFrame) {
        let terminatedTouchIDs = Set(
            inputFrame.touchesEndedThisFrame.map(\.id)
                + inputFrame.touchesCancelledThisFrame.map(\.id)
        )
        guard !terminatedTouchIDs.isEmpty else {
            return
        }

        capturedTouchIDs.subtract(terminatedTouchIDs)
    }

    private func filteredInputFrame(
        from inputFrame: InputFrame,
        excludingTouchIDs consumedTouchIDs: Set<Int>
    ) -> InputFrame {
        guard !consumedTouchIDs.isEmpty else {
            return inputFrame
        }

        var filtered = inputFrame
        filtered.touch.activeTouches.removeAll(where: { consumedTouchIDs.contains($0.id) })
        filtered.touch.touchesBeganThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
        filtered.touch.touchesMovedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
        filtered.touch.touchesEndedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
        filtered.touch.touchesCancelledThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
        return filtered
    }
}
