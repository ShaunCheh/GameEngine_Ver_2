import CoreGraphics
import Foundation

@MainActor
final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        struct TouchpadConfiguration {
            var steeringTravelWidthRatio: CGFloat = 0.3
            var throttleTravelHeightRatio: CGFloat = 0.55
            var minimumSteeringTravel: CGFloat = 72
            var maximumSteeringTravel: CGFloat = 220
            var minimumThrottleTravel: CGFloat = 96
            var maximumThrottleTravel: CGFloat = 260
        }

        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var steeringDeadZoneRatio: CGFloat = 0.12
        var inputMode: VirtualControlsInputMode = .sliders
        var touchpad = TouchpadConfiguration()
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
            return TouchpadVirtualControlsDriver()
        }
    }

    private func reset() {
        inputDriver.reset()
        currentState = .disabled
    }
}

extension VirtualControlsSystem.Configuration {
    func adjustedSteeringValue(_ rawValue: CGFloat) -> CGFloat {
        let magnitude = abs(rawValue)
        guard magnitude > steeringDeadZoneRatio else {
            return 0
        }

        let scaledMagnitude = min(
            (magnitude - steeringDeadZoneRatio)
                / max(1 - steeringDeadZoneRatio, 0.001),
            1
        )
        return rawValue.sign == .minus ? -scaledMagnitude : scaledMagnitude
    }
}
