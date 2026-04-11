import CoreGraphics
import Foundation

@MainActor
final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var joystickDeadZoneRatio: CGFloat = 0.22
    }

    private let configuration: Configuration
    private var joystickTouchID: Int?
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
        let previousButtonTouchIDs = buttonTouchIDs
        var consumedTouchIDs: Set<Int> = []

        captureNewTouches(
            from: context.rawInput.touchesBeganThisFrame,
            layout: layout,
            consumedTouchIDs: &consumedTouchIDs
        )

        let joystickState = buildJoystickState(
            inputFrame: context.rawInput,
            layout: layout,
            consumedTouchIDs: &consumedTouchIDs
        )
        let buttonStates = buildButtonStates(
            inputFrame: context.rawInput,
            layout: layout,
            previousButtonTouchIDs: previousButtonTouchIDs,
            consumedTouchIDs: &consumedTouchIDs
        )

        var state = VirtualControlsState.idle(layout: layout)
        state.joystick = joystickState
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
            if captureJoystickTouchIfNeeded(touch, layout: layout) {
                consumedTouchIDs.insert(touch.id)
                continue
            }

            if captureButtonTouchIfNeeded(touch, layout: layout) {
                consumedTouchIDs.insert(touch.id)
            }
        }
    }

    private func captureJoystickTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
        guard joystickTouchID == nil else {
            return false
        }

        guard layout.joystickActivationFrame.contains(touch.location) else {
            return false
        }

        joystickTouchID = touch.id
        return true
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

    private func buildJoystickState(
        inputFrame: InputFrame,
        layout: VirtualControlsLayout,
        consumedTouchIDs: inout Set<Int>
    ) -> VirtualJoystickState {
        let state = VirtualJoystickState(
            touchID: nil,
            knobPosition: layout.joystickBaseCenter,
            displacement: .zero,
            normalizedVector: .zero,
            magnitude: 0,
            isActive: false
        )

        guard let joystickTouchID else {
            return state
        }

        if let activeTouch = activeTouch(in: inputFrame, id: joystickTouchID) {
            consumedTouchIDs.insert(joystickTouchID)

            let rawDisplacement = CGVector(
                dx: activeTouch.location.x - layout.joystickBaseCenter.x,
                dy: activeTouch.location.y - layout.joystickBaseCenter.y
            )
            let clampedDisplacement = clamped(
                vector: rawDisplacement,
                maxLength: layout.joystickBaseRadius
            )
            let displacementLength = length(of: clampedDisplacement)
            let deadZoneDistance = layout.joystickBaseRadius * configuration.joystickDeadZoneRatio
            let normalizedVector: CGVector
            let magnitude: CGFloat

            if displacementLength > deadZoneDistance {
                let direction = normalized(clampedDisplacement)
                magnitude = min(
                    (displacementLength - deadZoneDistance)
                        / max(layout.joystickBaseRadius - deadZoneDistance, 0.001),
                    1
                )
                normalizedVector = CGVector(
                    dx: direction.dx * magnitude,
                    dy: direction.dy * magnitude
                )
            } else {
                magnitude = 0
                normalizedVector = .zero
            }

            return VirtualJoystickState(
                touchID: joystickTouchID,
                knobPosition: CGPoint(
                    x: layout.joystickBaseCenter.x + clampedDisplacement.dx,
                    y: layout.joystickBaseCenter.y + clampedDisplacement.dy
                ),
                displacement: clampedDisplacement,
                normalizedVector: normalizedVector,
                magnitude: magnitude,
                isActive: true
            )
        }

        if frameContainsTouchTermination(inputFrame, id: joystickTouchID) {
            consumedTouchIDs.insert(joystickTouchID)
        }

        self.joystickTouchID = nil
        return state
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
        length(of: CGVector(dx: lhs.x - rhs.x, dy: lhs.y - rhs.y))
    }

    private func length(of vector: CGVector) -> CGFloat {
        sqrt(vector.dx * vector.dx + vector.dy * vector.dy)
    }

    private func normalized(_ vector: CGVector) -> CGVector {
        let vectorLength = length(of: vector)
        guard vectorLength > 0 else {
            return .zero
        }

        return CGVector(dx: vector.dx / vectorLength, dy: vector.dy / vectorLength)
    }

    private func clamped(vector: CGVector, maxLength: CGFloat) -> CGVector {
        let vectorLength = length(of: vector)
        guard vectorLength > maxLength, vectorLength > 0 else {
            return vector
        }

        let scale = maxLength / vectorLength
        return CGVector(dx: vector.dx * scale, dy: vector.dy * scale)
    }

    private func reset() {
        joystickTouchID = nil
        buttonTouchIDs.removeAll(keepingCapacity: true)
        currentState = .disabled
    }
}
