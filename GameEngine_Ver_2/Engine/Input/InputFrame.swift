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
}

struct MouseState: Equatable {
    var position: CGPoint?
    var delta: CGVector = .zero
    var scrollDelta: CGVector = .zero
    var pressedButtons: Set<MouseButton> = []
}

struct TouchState: Equatable {
    var points: [TouchPoint] = []
}

struct InputFrame: Equatable {
    var keyboard: KeyboardState = .init()
    var mouse: MouseState = .init()
    var touch: TouchState = .init()

    var pressedKeys: Set<KeyCode> {
        keyboard.pressedKeys
    }

    var pressedMouseButtons: Set<MouseButton> {
        mouse.pressedButtons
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

    var touches: [TouchPoint] {
        touch.points
    }

    static let empty = InputFrame()
}
