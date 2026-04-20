import Foundation
import Metal

@MainActor
final class RaceHUDMetalRenderer: MetalComposableRenderer {
    private struct PendingRaceHUDMetalFrame {
        var frameIndex: UInt64
        var hud: RenderRaceHUDSnapshot
    }

    private let raceHUDMetalPipeline: RaceHUDMetalPipeline
    private var pendingFrame: PendingRaceHUDMetalFrame?

    init?(device: MTLDevice) {
        guard let raceHUDMetalPipeline = RaceHUDMetalPipeline(device: device) else {
            return nil
        }

        self.raceHUDMetalPipeline = raceHUDMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let hud = context.renderFrameSnapshot?.raceHUD else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingRaceHUDMetalFrame(
            frameIndex: context.frameIndex,
            hud: hud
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

        raceHUDMetalPipeline.encode(
            hud: pendingFrame.hud,
            presentation: envelope.presentation,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
