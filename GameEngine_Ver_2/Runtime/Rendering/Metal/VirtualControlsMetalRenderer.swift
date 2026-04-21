import Foundation
import Metal

@MainActor
final class VirtualControlsMetalRenderer: MetalComposableRenderer {
    private struct PendingVirtualControlsMetalFrame {
        var frameIndex: UInt64
        var presentation: VirtualControlsPresentation
    }

    private let virtualControlsMetalPipeline: VirtualControlsMetalPipeline
    private var pendingFrame: PendingVirtualControlsMetalFrame?

    init?(device: MTLDevice) {
        guard let virtualControlsMetalPipeline = VirtualControlsMetalPipeline(device: device) else {
            return nil
        }

        self.virtualControlsMetalPipeline = virtualControlsMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingVirtualControlsMetalFrame(
            frameIndex: context.frameIndex,
            presentation: context.virtualControlsPresentation ?? .hidden
        )
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex else {
            return
        }

        guard case .sliders(let sliderPresentation) = pendingFrame.presentation else {
            return
        }

        virtualControlsMetalPipeline.encode(
            sliderPresentation: sliderPresentation,
            presentation: envelope.presentation,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
