import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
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
    func renderFrame(_ context: RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRendererLifecycleAware: AnyObject {
    // Called when runtime lifecycle or host-surface state makes any cached
    // frame invalid for future onscreen submission.
    func invalidatePendingFrame()
}
