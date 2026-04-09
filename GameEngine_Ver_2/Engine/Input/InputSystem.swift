//
//  InputSystem.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import CoreGraphics
import Foundation

@MainActor
final class InputSystem {
    private struct ActiveTouchRecord {
        var id: Int
        var location: CGPoint
    }

    private struct InputAccumulator {
        var pressedKeys: Set<KeyCode> = []
        var pressedMouseButtons: Set<MouseButton> = []
        var pointerPosition: CGPoint?
        var activeTouches: [Int: ActiveTouchRecord] = [:]
    }

    private var accumulator = InputAccumulator()
    private var frameSerial: UInt64 = 0
    private(set) var currentFrame: InputFrame = .empty

    func sampleFrame(consuming events: [RawInputEvent]) -> InputFrame {
        frameSerial += 1

        var keyboard = KeyboardState(pressedKeys: accumulator.pressedKeys)
        var mouse = MouseState(
            position: accumulator.pointerPosition,
            pressedButtons: accumulator.pressedMouseButtons
        )
        var touch = TouchState()
        var activeTouches = accumulator.activeTouches
        var changedActiveTouches: [Int: TouchPoint] = [:]

        for event in events {
            switch event {
            case let .keyDown(keyCode):
                if keyboard.pressedKeys.insert(keyCode).inserted {
                    keyboard.pressedThisFrame.insert(keyCode)
                }

            case let .keyUp(keyCode):
                if keyboard.pressedKeys.remove(keyCode) != nil {
                    keyboard.releasedThisFrame.insert(keyCode)
                }

            case let .mouseMove(position, delta):
                mouse.position = position
                mouse.delta = accumulate(mouse.delta, delta)

            case let .mouseButtonDown(button, position):
                if let position {
                    mouse.position = position
                }

                if mouse.pressedButtons.insert(button).inserted {
                    mouse.pressedButtonsThisFrame.insert(button)
                }

            case let .mouseButtonUp(button, position):
                if let position {
                    mouse.position = position
                }

                if mouse.pressedButtons.remove(button) != nil {
                    mouse.releasedButtonsThisFrame.insert(button)
                }

            case let .scroll(delta):
                mouse.scrollDelta = accumulate(mouse.scrollDelta, delta)

            case let .touchBegan(rawTouch):
                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: rawTouch.previousLocation,
                    phase: .began
                )

                activeTouches[rawTouch.id] = ActiveTouchRecord(
                    id: rawTouch.id,
                    location: rawTouch.location
                )
                touch.touchesBeganThisFrame.append(touchPoint)
                changedActiveTouches[rawTouch.id] = touchPoint

            case let .touchMoved(rawTouch):
                let previousLocation =
                    rawTouch.previousLocation
                    ?? activeTouches[rawTouch.id]?.location

                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: previousLocation,
                    phase: .moved
                )

                activeTouches[rawTouch.id] = ActiveTouchRecord(
                    id: rawTouch.id,
                    location: rawTouch.location
                )
                touch.touchesMovedThisFrame.append(touchPoint)
                changedActiveTouches[rawTouch.id] = touchPoint

            case let .touchEnded(rawTouch):
                let previousLocation =
                    rawTouch.previousLocation
                    ?? activeTouches[rawTouch.id]?.location

                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: previousLocation,
                    phase: .ended
                )

                activeTouches.removeValue(forKey: rawTouch.id)
                touch.touchesEndedThisFrame.append(touchPoint)

            case let .touchCancelled(rawTouch):
                let previousLocation =
                    rawTouch.previousLocation
                    ?? activeTouches[rawTouch.id]?.location

                let touchPoint = TouchPoint(
                    id: rawTouch.id,
                    location: rawTouch.location,
                    previousLocation: previousLocation,
                    phase: .cancelled
                )

                activeTouches.removeValue(forKey: rawTouch.id)
                touch.touchesCancelledThisFrame.append(touchPoint)
            }
        }

        sortTouchLists(&touch)

        accumulator.pressedKeys = keyboard.pressedKeys
        accumulator.pressedMouseButtons = mouse.pressedButtons
        accumulator.pointerPosition = mouse.position
        accumulator.activeTouches = activeTouches

        touch.activeTouches = activeTouches.keys.sorted().compactMap { touchID in
            if let changedTouch = changedActiveTouches[touchID] {
                return changedTouch
            }

            guard let activeTouch = activeTouches[touchID] else {
                return nil
            }

            return TouchPoint(
                id: activeTouch.id,
                location: activeTouch.location,
                previousLocation: activeTouch.location,
                phase: .stationary
            )
        }

        currentFrame = InputFrame(
            serial: frameSerial,
            keyboard: keyboard,
            mouse: mouse,
            touch: touch
        )
        return currentFrame
    }

    func clearTransientState() {
        accumulator = InputAccumulator()
        frameSerial = 0
        currentFrame = .empty
    }

    func resetFrameBoundary() {
        currentFrame = InputFrame(
            serial: frameSerial,
            keyboard: KeyboardState(pressedKeys: accumulator.pressedKeys),
            mouse: MouseState(
                position: accumulator.pointerPosition,
                pressedButtons: accumulator.pressedMouseButtons
            ),
            touch: TouchState(
                activeTouches: accumulator.activeTouches.keys.sorted().compactMap { touchID in
                    guard let activeTouch = accumulator.activeTouches[touchID] else {
                        return nil
                    }

                    return TouchPoint(
                        id: activeTouch.id,
                        location: activeTouch.location,
                        previousLocation: activeTouch.location,
                        phase: .stationary
                    )
                }
            )
        )
    }

    private func sortTouchLists(_ touch: inout TouchState) {
        touch.touchesBeganThisFrame.sort(by: sortTouchPointsByID)
        touch.touchesMovedThisFrame.sort(by: sortTouchPointsByID)
        touch.touchesEndedThisFrame.sort(by: sortTouchPointsByID)
        touch.touchesCancelledThisFrame.sort(by: sortTouchPointsByID)
    }

    private func accumulate(_ lhs: CGVector, _ rhs: CGVector) -> CGVector {
        CGVector(dx: lhs.dx + rhs.dx, dy: lhs.dy + rhs.dy)
    }

    private func sortTouchPointsByID(lhs: TouchPoint, rhs: TouchPoint) -> Bool {
        lhs.id < rhs.id
    }
}
