import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    // Carries the immutable scene description generated after engine update.
    // Stage 0 keeps this minimal, then later stages grow it into the full car,
    // track, camera, and HUD-facing render snapshot for the racing engine.
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
    var virtualControlsPresentation: VirtualControlsPresentation? = nil
    var raceOverlayActions: RaceOverlayActions = .none
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    // Consumers can rewrite gameplayInput and attach higher-level semantics.
    func processFrameInput(_ context: inout RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update so renderers can consume the latest frame state.
    // Surface-backed renderers should treat this as a snapshot submission point,
    // not as permission to fetch drawables or present directly. Host views own
    // drawable lifetime and must start the real onscreen draw pass themselves.
    // That rule stays in place when the scene evolves from a demo triangle to
    // a full racing world with cars, track geometry, HUD, and overlays.
    func renderFrame(_ context: RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRendererLifecycleAware: AnyObject {
    // Called when runtime lifecycle or host-surface state makes any cached
    // frame invalid for future onscreen submission.
    func invalidatePendingFrame()
}
