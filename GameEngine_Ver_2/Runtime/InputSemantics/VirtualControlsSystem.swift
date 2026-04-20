import CoreGraphics
import Foundation

@MainActor
final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var steeringDeadZoneRatio: CGFloat = 0.12
    }

    private let configuration: Configuration
    private var axisTouchIDs: [VirtualAxisKind: Int] = [:]
    private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]

    private(set) var currentState: VirtualControlsState = .disabled

    init() {
        self.configuration = Configuration()
    }

    init(configuration: Configuration) {
        self.configuration = configuration
    }

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              let viewportLayout = context.viewportLayout,
              let layout = VirtualControlsLayout.make(
                  presentation: presentation,
                  viewportLayout: viewportLayout,
                  viewportID: .virtualControls,
                  handedness: configuration.handedness
              )
        else {
            reset()
            context.virtualControls = .disabled
            context.gameplayInput = context.rawInput
            return
        }
        let previousAxisTouchIDs = axisTouchIDs
        let previousButtonTouchIDs = buttonTouchIDs
        var consumedTouchIDs: Set<Int> = []

        captureNewTouches(
            from: context.rawInput.touchesBeganThisFrame,
            layout: layout,
            consumedTouchIDs: &consumedTouchIDs
        )

        let axisStates = buildAxisStates(
            inputFrame: context.rawInput,
            layout: layout,
            previousAxisTouchIDs: previousAxisTouchIDs,
            consumedTouchIDs: &consumedTouchIDs
        )
        let buttonStates = buildButtonStates(
            inputFrame: context.rawInput,
            layout: layout,
            previousButtonTouchIDs: previousButtonTouchIDs,
            consumedTouchIDs: &consumedTouchIDs
        )

        var state = VirtualControlsState.idle(layout: layout)
        state.axes = axisStates
        state.buttons = buttonStates
        state.consumedTouchIds = consumedTouchIDs

        currentState = state
        context.virtualControls = state
        context.gameplayInput = filteredInputFrame(
            from: context.rawInput,
            excludingTouchIDs: consumedTouchIDs
        )
    }

    private func captureNewTouches(
        from beganTouches: [TouchPoint],
        layout: VirtualControlsLayout,
        consumedTouchIDs: inout Set<Int>
    ) {
        for touch in beganTouches.sorted(by: { $0.id < $1.id }) {
            if captureAxisTouchIfNeeded(touch, layout: layout) {
                consumedTouchIDs.insert(touch.id)
                continue
            }

            if captureButtonTouchIfNeeded(touch, layout: layout) {
                consumedTouchIDs.insert(touch.id)
            }
        }
    }

    private func captureAxisTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
        for axisLayout in layout.axisSliderLayouts {
            guard axisTouchIDs[axisLayout.kind] == nil else {
                continue
            }

            if axisLayout.activationFrame.contains(touch.location) {
                axisTouchIDs[axisLayout.kind] = touch.id
                return true
            }
        }

        return false
    }

    private func captureButtonTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
        for buttonLayout in layout.buttonLayouts {
            guard buttonTouchIDs[buttonLayout.kind] == nil else {
                continue
            }

            if distance(from: touch.location, to: buttonLayout.center) <= buttonLayout.hitRadius {
                buttonTouchIDs[buttonLayout.kind] = touch.id
                return true
            }
        }

        return false
    }

    private func buildAxisStates(
        inputFrame: InputFrame,
        layout: VirtualControlsLayout,
        previousAxisTouchIDs: [VirtualAxisKind: Int],
        consumedTouchIDs: inout Set<Int>
    ) -> [VirtualAxisKind: VirtualAxisSliderState] {
        var states: [VirtualAxisKind: VirtualAxisSliderState] = [:]

        for axisLayout in layout.axisSliderLayouts {
            let kind = axisLayout.kind
            let previousTouchID = previousAxisTouchIDs[kind]
            var currentTouchID = axisTouchIDs[kind]
            var state = VirtualAxisSliderState(
                kind: kind,
                value: axisLayout.neutralValue,
                thumbCenter: axisLayout.thumbCenter(for: axisLayout.neutralValue)
            )

            if let trackedTouchID = currentTouchID {
                if let activeTouch = activeTouch(in: inputFrame, id: trackedTouchID) {
                    consumedTouchIDs.insert(trackedTouchID)
                    let rawValue = axisLayout.value(for: activeTouch.location)
                    let resolvedValue = adjustedValue(
                        rawValue,
                        for: kind
                    )
                    state.touchID = trackedTouchID
                    state.value = resolvedValue
                    state.thumbCenter = axisLayout.thumbCenter(for: resolvedValue)
                    state.isActive = true
                } else {
                    if frameContainsTouchTermination(inputFrame, id: trackedTouchID) {
                        consumedTouchIDs.insert(trackedTouchID)
                    }
                    axisTouchIDs.removeValue(forKey: kind)
                    currentTouchID = nil
                }
            }

            if currentTouchID == nil {
                state.touchID = nil
                state.value = axisLayout.neutralValue
                state.thumbCenter = axisLayout.thumbCenter(for: axisLayout.neutralValue)
                state.isActive = false
            }

            state.pressedThisFrame = previousTouchID == nil && currentTouchID != nil
            state.releasedThisFrame = previousTouchID != nil && currentTouchID == nil
            states[kind] = state
        }

        return states
    }

    private func buildButtonStates(
        inputFrame: InputFrame,
        layout: VirtualControlsLayout,
        previousButtonTouchIDs: [VirtualControlButtonKind: Int],
        consumedTouchIDs: inout Set<Int>
    ) -> [VirtualControlButtonKind: VirtualControlButtonState] {
        var states: [VirtualControlButtonKind: VirtualControlButtonState] = [:]

        for buttonLayout in layout.buttonLayouts {
            let kind = buttonLayout.kind
            let previousTouchID = previousButtonTouchIDs[kind]
            var currentTouchID = buttonTouchIDs[kind]

            if let trackedTouchID = currentTouchID {
                if activeTouch(in: inputFrame, id: trackedTouchID) != nil {
                    consumedTouchIDs.insert(trackedTouchID)
                } else {
                    if frameContainsTouchTermination(inputFrame, id: trackedTouchID) {
                        consumedTouchIDs.insert(trackedTouchID)
                    }
                    buttonTouchIDs.removeValue(forKey: kind)
                    currentTouchID = nil
                }
            }

            var state = VirtualControlButtonState(kind: kind)
            state.touchID = currentTouchID
            state.isPressed = currentTouchID != nil
            state.pressedThisFrame = previousTouchID == nil && currentTouchID != nil
            state.releasedThisFrame = previousTouchID != nil && currentTouchID == nil
            states[kind] = state
        }

        for kind in VirtualControlButtonKind.allCases where states[kind] == nil {
            states[kind] = VirtualControlButtonState(kind: kind)
        }

        return states
    }

    private func adjustedValue(
        _ rawValue: CGFloat,
        for axisKind: VirtualAxisKind
    ) -> CGFloat {
        switch axisKind {
        case .steering:
            let magnitude = abs(rawValue)
            guard magnitude > configuration.steeringDeadZoneRatio else {
                return 0
            }

            let scaledMagnitude = min(
                (magnitude - configuration.steeringDeadZoneRatio)
                    / max(1 - configuration.steeringDeadZoneRatio, 0.001),
                1
            )
            return rawValue.sign == .minus ? -scaledMagnitude : scaledMagnitude
        case .throttle, .brake:
            return rawValue
        }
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

    private func activeTouch(in inputFrame: InputFrame, id: Int) -> TouchPoint? {
        inputFrame.activeTouches.first(where: { $0.id == id })
    }

    private func frameContainsTouchTermination(_ inputFrame: InputFrame, id: Int) -> Bool {
        inputFrame.touchesEndedThisFrame.contains(where: { $0.id == id })
            || inputFrame.touchesCancelledThisFrame.contains(where: { $0.id == id })
    }

    private func distance(from lhs: CGPoint, to rhs: CGPoint) -> CGFloat {
        let dx = lhs.x - rhs.x
        let dy = lhs.y - rhs.y
        return sqrt(dx * dx + dy * dy)
    }

    private func reset() {
        axisTouchIDs.removeAll(keepingCapacity: true)
        buttonTouchIDs.removeAll(keepingCapacity: true)
        currentState = .disabled
    }
}
