import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var input: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    func processFrameInput(_ context: RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}
