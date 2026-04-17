import Metal

/// Exposes only the Metal device needed to create pipelines and command queues.
/// This contract is intentionally narrow so renderers cannot also reach into a
/// host view and fetch drawables at arbitrary times.
@MainActor
protocol MetalDeviceProviding: AnyObject {
    var metalDevice: MTLDevice? { get }
}

/// Lets a renderer ask the host for a redraw without implying that a drawable
/// is available right now. Hosts stay in charge of when a real draw pass starts.
@MainActor
protocol MetalDrawScheduling: AnyObject {
    func requestDraw()
}

/// Accepts a host-owned render target for a single onscreen submission.
/// Implementations must not cache the drawable or assume they can present it
/// more than once. Future car scene, HUD, and overlay passes must still funnel
/// through this single host-owned submission point.
@MainActor
protocol MetalFrameDrawing: AnyObject {
    func drawPendingFrame(to renderTarget: MetalRenderTarget)
}
