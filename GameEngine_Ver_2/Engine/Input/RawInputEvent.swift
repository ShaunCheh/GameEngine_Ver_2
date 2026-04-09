//
//  RawInputEvent.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import CoreGraphics
import Foundation

struct KeyCode: Hashable {
    let rawValue: UInt16

    init(_ rawValue: UInt16) {
        self.rawValue = rawValue
    }
}

enum MouseButton: Hashable {
    case left
    case right
    case middle
    case other(Int)
}

enum TouchPhase: String {
    case began
    case moved
    case ended
    case cancelled
}

struct TouchPoint: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
    var phase: TouchPhase
}

enum RawInputEvent: Equatable {
    case keyDown(KeyCode)
    case keyUp(KeyCode)
    case mouseMove(position: CGPoint, delta: CGVector)
    case mouseButtonDown(button: MouseButton, position: CGPoint?)
    case mouseButtonUp(button: MouseButton, position: CGPoint?)
    case scroll(delta: CGVector)
    case touch(TouchPoint)
}
