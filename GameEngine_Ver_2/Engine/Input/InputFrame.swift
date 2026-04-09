//
//  InputFrame.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import CoreGraphics
import Foundation

struct KeyboardState: Equatable {
    var pressedKeys: Set<KeyCode> = []
    var pressedThisFrame: Set<KeyCode> = []
    var releasedThisFrame: Set<KeyCode> = []

    func isPressed(_ keyCode: KeyCode) -> Bool {
        pressedKeys.contains(keyCode)
    }
}

struct MouseState: Equatable {
    var position: CGPoint?
    var delta: CGVector = .zero
    var scrollDelta: CGVector = .zero
    var pressedButtons: Set<MouseButton> = []
    var pressedButtonsThisFrame: Set<MouseButton> = []
    var releasedButtonsThisFrame: Set<MouseButton> = []

    func isPressed(_ button: MouseButton) -> Bool {
        pressedButtons.contains(button)
    }
}

struct TouchState: Equatable {
    var activeTouches: [TouchPoint] = []
    var touchesBeganThisFrame: [TouchPoint] = []
    var touchesMovedThisFrame: [TouchPoint] = []
    var touchesEndedThisFrame: [TouchPoint] = []
    var touchesCancelledThisFrame: [TouchPoint] = []

    var changedTouches: [TouchPoint] {
        touchesBeganThisFrame
            + touchesMovedThisFrame
            + touchesEndedThisFrame
            + touchesCancelledThisFrame
    }

    func activeTouch(id: Int) -> TouchPoint? {
        activeTouches.first(where: { $0.id == id })
    }
}

struct InputFrame: Equatable {
    var serial: UInt64 = 0
    var keyboard: KeyboardState = .init()
    var mouse: MouseState = .init()
    var touch: TouchState = .init()

    var pressedKeys: Set<KeyCode> {
        keyboard.pressedKeys
    }

    var pressedKeysThisFrame: Set<KeyCode> {
        keyboard.pressedThisFrame
    }

    var releasedKeysThisFrame: Set<KeyCode> {
        keyboard.releasedThisFrame
    }

    var pressedMouseButtons: Set<MouseButton> {
        mouse.pressedButtons
    }

    var pressedMouseButtonsThisFrame: Set<MouseButton> {
        mouse.pressedButtonsThisFrame
    }

    var releasedMouseButtonsThisFrame: Set<MouseButton> {
        mouse.releasedButtonsThisFrame
    }

    var pointerPosition: CGPoint? {
        mouse.position
    }

    var pointerDelta: CGVector {
        mouse.delta
    }

    var scrollDelta: CGVector {
        mouse.scrollDelta
    }

    var activeTouches: [TouchPoint] {
        touch.activeTouches
    }

    var touches: [TouchPoint] {
        touch.activeTouches
    }

    var touchesBeganThisFrame: [TouchPoint] {
        touch.touchesBeganThisFrame
    }

    var touchesMovedThisFrame: [TouchPoint] {
        touch.touchesMovedThisFrame
    }

    var touchesEndedThisFrame: [TouchPoint] {
        touch.touchesEndedThisFrame
    }

    var touchesCancelledThisFrame: [TouchPoint] {
        touch.touchesCancelledThisFrame
    }

    var changedTouches: [TouchPoint] {
        touch.changedTouches
    }

    static let empty = InputFrame()
}
