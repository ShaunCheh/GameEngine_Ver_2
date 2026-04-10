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
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}

@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    func renderFrame(_ context: RuntimeFrameContext) {
        let _ = context.presentation
        let _ = context.viewportLayout
        let _ = context.renderFrameSnapshot
    }
}
