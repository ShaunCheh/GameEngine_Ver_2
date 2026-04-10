//
//  EngineCore.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}

@MainActor
protocol RenderableEngineCore: EngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot
}

@MainActor
final class PlaceholderEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame) {
        // Stage 1 only establishes the runtime-to-engine boundary.
    }
}
