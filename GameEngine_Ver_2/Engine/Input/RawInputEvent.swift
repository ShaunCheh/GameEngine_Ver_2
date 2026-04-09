//
//  RawInputEvent.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import CoreGraphics
import Foundation

struct KeyCode: Hashable, ExpressibleByIntegerLiteral {
    let rawValue: UInt16

    init(_ rawValue: UInt16) {
        self.rawValue = rawValue
    }

    init(integerLiteral value: UInt16) {
        self.rawValue = value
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
    case stationary
    case ended
    case cancelled

    var isActive: Bool {
        switch self {
        case .began, .moved, .stationary:
            return true
        case .ended, .cancelled:
            return false
        }
    }
}

struct RawTouchEvent: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
}

struct TouchPoint: Equatable {
    var id: Int
    var location: CGPoint
    var previousLocation: CGPoint?
    var phase: TouchPhase

    var delta: CGVector {
        guard let previousLocation else {
            return .zero
        }

        return CGVector(
            dx: location.x - previousLocation.x,
            dy: location.y - previousLocation.y
        )
    }
}

enum RawInputEvent: Equatable {
    case keyDown(KeyCode)
    case keyUp(KeyCode)
    case mouseMove(position: CGPoint, delta: CGVector)
    case mouseButtonDown(button: MouseButton, position: CGPoint?)
    case mouseButtonUp(button: MouseButton, position: CGPoint?)
    case scroll(delta: CGVector)
    case touchBegan(RawTouchEvent)
    case touchMoved(RawTouchEvent)
    case touchEnded(RawTouchEvent)
    case touchCancelled(RawTouchEvent)
}
