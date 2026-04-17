import CoreGraphics
import Metal

/// Carries only the shared frame metadata that a higher-level combined drawer
/// can pass down after the host has created the real render target.
/// Stage 0 freezes this seam so later mesh, track, and HUD work can expand the
/// scene data without leaking drawable ownership back into scene renderers.
struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
    var depthStencilPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalComposableRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    /// Encodes the renderer's pending frame into an encoder owned by a combined
    /// drawer. Implementations must not fetch drawables, create their own
    /// command buffers, or call present. That encode-only rule remains stable
    /// when `SceneMetalRenderer` later swaps from the triangle demo to mesh,
    /// track, and additional racing-scene content.
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    )

    /// Returns a clear color only when this renderer owns scene clear
    /// semantics for the specified pending frame. Overlay renderers should use
    /// the default nil implementation.
    func clearColor(matching frameIndex: UInt64) -> RenderClearColor?
}

extension MetalComposableRenderer {
    func clearColor(matching frameIndex: UInt64) -> RenderClearColor? {
        nil
    }
}
