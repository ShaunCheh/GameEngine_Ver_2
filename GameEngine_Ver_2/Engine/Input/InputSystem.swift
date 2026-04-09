//
//  InputSystem.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
final class InputSystem {
    private(set) var currentFrame: InputFrame = .empty

    func sampleFrame(consuming events: [RawInputEvent]) -> InputFrame {
        _ = events

        // Stage 1 only fixes the ownership boundary. Frame semantics land in stage 3.
        currentFrame = .empty
        return currentFrame
    }

    func clearTransientState() {
        currentFrame = .empty
    }

    func resetFrameBoundary() {
        currentFrame = .empty
    }
}
