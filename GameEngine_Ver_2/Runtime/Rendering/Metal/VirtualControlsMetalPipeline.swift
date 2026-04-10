import Metal

@MainActor
final class VirtualControlsMetalPipeline {
    /// Stage 2 reserves the Metal overlay call shape without drawing anything.
    /// Stage 3 will replace this no-op with the real virtual-controls encoding.
    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        _ = virtualControls
        _ = presentation
        _ = colorPixelFormat
        _ = encoder
    }
}
