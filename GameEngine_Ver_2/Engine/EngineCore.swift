//
//  EngineCore.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
/// Owns the mutable simulation state for the running game.
/// Stage 0 intentionally keeps all future racing logic behind this seam so
/// runtime and renderer code do not reach back into vehicle or race state.
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
/// Optional higher-level input entry point for platforms that expose virtual
/// controls. Racing-specific input semantics should still be resolved before
/// the renderer sees a frame snapshot.
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}

@MainActor
/// Stage 6 extends the higher-level input seam with overlay actions so restart
/// buttons and later HUD widgets can feed gameplay without abusing virtual
/// controls or forcing `GameRuntime` to restart the full application loop.
protocol RaceOverlayAwareEngineCore: VirtualControlsAwareEngineCore {
    func update(
        deltaTime: TimeInterval,
        input: InputFrame,
        virtualControls: VirtualControlsState,
        raceOverlayActions: RaceOverlayActions
    )
}

@MainActor
/// Produces an immutable render snapshot after `update(...)` has advanced the
/// simulation. `CarPreviewEngine` and the later `RacingGameEngine` should both
/// keep using this handoff so renderers never read mutable gameplay state.
protocol RenderableEngineCore: EngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot
}

@MainActor
final class PlaceholderEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame) {
        // Stage 1 only establishes the runtime-to-engine boundary.
    }
}
