import CoreGraphics
import Foundation

@MainActor
final class TouchpadVirtualControlsDriver: VirtualControlsInputDriver {
    let mode: VirtualControlsInputMode = .touchpad

    private var gestureState = TouchpadGestureState()

    func processFrame(
        inputFrame: InputFrame,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        configuration: VirtualControlsSystem.Configuration
    ) -> VirtualControlsFrameResult? {
        guard let controlBounds = ViewportLayoutGeometry.effectiveLayoutBounds(
            for: .virtualControls,
            in: viewportLayout,
            presentation: presentation
        ),
        controlBounds.width > 0,
        controlBounds.height > 0 else {
            return nil
        }

        let previousTouchID = gestureState.touchID
        var consumedTouchIDs: Set<Int> = []

        captureTouchIfNeeded(
            from: inputFrame.touchesBeganThisFrame,
            within: controlBounds,
            consumedTouchIDs: &consumedTouchIDs
        )

        var currentTouchID = gestureState.touchID
        var state = VirtualControlsState.idle(mode: mode)
        var steeringState = state.axisState(for: .steering)
        var throttleState = state.axisState(for: .throttle)

        if let trackedTouchID = currentTouchID {
            if let activeTouch = activeTouch(in: inputFrame, id: trackedTouchID) {
                consumedTouchIDs.insert(trackedTouchID)
                gestureState.update(with: activeTouch)

                let controlValues = resolvedControlValues(
                    for: gestureState,
                    bounds: controlBounds,
                    configuration: configuration
                )
                steeringState.value = controlValues.steering
                steeringState.isActive = true
                throttleState.value = controlValues.throttle
                throttleState.isActive = true
            } else {
                if frameContainsTouchTermination(inputFrame, id: trackedTouchID) {
                    consumedTouchIDs.insert(trackedTouchID)
                }
                gestureState.clear()
                currentTouchID = nil
            }
        }

        let pressedThisFrame = previousTouchID == nil && currentTouchID != nil
        let releasedThisFrame = previousTouchID != nil && currentTouchID == nil

        steeringState.pressedThisFrame = pressedThisFrame
        steeringState.releasedThisFrame = releasedThisFrame
        throttleState.pressedThisFrame = pressedThisFrame
        throttleState.releasedThisFrame = releasedThisFrame

        state.axes[.steering] = steeringState
        state.axes[.throttle] = throttleState
        state.consumedTouchIds = consumedTouchIDs

        let touchpadPresentation = TouchpadVirtualControlsPresentation(
            padFrame: controlBounds,
            anchorPoint: currentTouchID != nil ? gestureState.anchorPoint : nil,
            currentPoint: currentTouchID != nil ? gestureState.currentPoint : nil,
            steeringValue: steeringState.value,
            throttleValue: throttleState.value
        )

        return VirtualControlsFrameResult(
            state: state,
            presentation: .touchpad(touchpadPresentation)
        )
    }

    func reset() {
        gestureState.clear()
    }

    private func captureTouchIfNeeded(
        from beganTouches: [TouchPoint],
        within controlBounds: CGRect,
        consumedTouchIDs: inout Set<Int>
    ) {
        guard gestureState.touchID == nil else {
            return
        }

        for touch in beganTouches.sorted(by: { $0.id < $1.id }) where controlBounds.contains(touch.location) {
            gestureState.begin(with: touch)
            consumedTouchIDs.insert(touch.id)
            return
        }
    }

    private func resolvedControlValues(
        for gestureState: TouchpadGestureState,
        bounds: CGRect,
        configuration: VirtualControlsSystem.Configuration
    ) -> (steering: CGFloat, throttle: CGFloat) {
        let touchpad = configuration.touchpad
        let steeringTravel = clamped(
            bounds.width * touchpad.steeringTravelWidthRatio,
            min: touchpad.minimumSteeringTravel,
            max: touchpad.maximumSteeringTravel
        )
        let throttleTravel = clamped(
            bounds.height * touchpad.throttleTravelHeightRatio,
            min: touchpad.minimumThrottleTravel,
            max: touchpad.maximumThrottleTravel
        )

        let horizontalOffset = gestureState.currentPoint.x - gestureState.anchorPoint.x
        let verticalOffset = gestureState.anchorPoint.y - gestureState.currentPoint.y

        let rawSteering = clamped(
            horizontalOffset / max(steeringTravel, 0.001),
            min: -1,
            max: 1
        )
        let throttle = clamped(
            max(verticalOffset, 0) / max(throttleTravel, 0.001),
            min: 0,
            max: 1
        )

        return (
            steering: configuration.adjustedSteeringValue(rawSteering),
            throttle: throttle
        )
    }

    private func activeTouch(in inputFrame: InputFrame, id: Int) -> TouchPoint? {
        inputFrame.activeTouches.first(where: { $0.id == id })
    }

    private func frameContainsTouchTermination(_ inputFrame: InputFrame, id: Int) -> Bool {
        inputFrame.touchesEndedThisFrame.contains(where: { $0.id == id })
            || inputFrame.touchesCancelledThisFrame.contains(where: { $0.id == id })
    }

    private func clamped(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, minimum), maximum)
    }
}

private struct TouchpadGestureState {
    var touchID: Int?
    var anchorPoint: CGPoint = .zero
    var currentPoint: CGPoint = .zero

    mutating func begin(with touch: TouchPoint) {
        touchID = touch.id
        anchorPoint = touch.location
        currentPoint = touch.location
    }

    mutating func update(with touch: TouchPoint) {
        currentPoint = touch.location
    }

    mutating func clear() {
        touchID = nil
        anchorPoint = .zero
        currentPoint = .zero
    }
}
