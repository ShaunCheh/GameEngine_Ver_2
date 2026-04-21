import CoreGraphics
import Foundation

@MainActor
final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var steeringDeadZoneRatio: CGFloat = 0.12
        var inputMode: VirtualControlsInputMode = .sliders
    }

    private let configuration: Configuration
    private let inputDriver: any VirtualControlsInputDriver

    private(set) var currentState: VirtualControlsState = .disabled

    convenience init() {
        self.init(configuration: Configuration())
    }

    init(configuration: Configuration) {
        self.configuration = configuration
        self.inputDriver = Self.makeInputDriver(for: configuration.inputMode)
    }

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              let viewportLayout = context.viewportLayout,
              let frameResult = inputDriver.processFrame(
                  inputFrame: context.rawInput,
                  presentation: presentation,
                  viewportLayout: viewportLayout,
                  configuration: configuration
              )
        else {
            reset()
            context.virtualControls = .disabled
            context.virtualControlsPresentation = .hidden
            context.gameplayInput = context.rawInput
            return
        }
        currentState = frameResult.state
        context.virtualControls = frameResult.state
        context.virtualControlsPresentation = frameResult.presentation
        context.gameplayInput = filteredInputFrame(
            from: context.rawInput,
            excludingTouchIDs: frameResult.state.consumedTouchIds
        )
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

    private static func makeInputDriver(for mode: VirtualControlsInputMode) -> any VirtualControlsInputDriver {
        switch mode {
        case .sliders:
            return SliderVirtualControlsDriver()
        case .touchpad:
            NSLog(
                "[VirtualControlsSystem] kind=inputModeFallback requested=%@ fallback=%@",
                mode.rawValue,
                VirtualControlsInputMode.sliders.rawValue
            )
            return SliderVirtualControlsDriver()
        }
    }

    private func reset() {
        inputDriver.reset()
        currentState = .disabled
    }
}
