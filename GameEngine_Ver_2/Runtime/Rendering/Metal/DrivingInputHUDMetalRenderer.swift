import Foundation
import Metal

@MainActor
final class DrivingInputHUDMetalRenderer: MetalComposableRenderer {
    private struct PendingDrivingInputHUDMetalFrame {
        var frameIndex: UInt64
        var drivingInputHUD: RenderDrivingInputHUDSnapshot
    }

    private let drivingInputHUDMetalPipeline: DrivingInputHUDMetalPipeline
    private var pendingFrame: PendingDrivingInputHUDMetalFrame?

    init?(device: MTLDevice) {
        guard let drivingInputHUDMetalPipeline = DrivingInputHUDMetalPipeline(device: device) else {
            return nil
        }

        self.drivingInputHUDMetalPipeline = drivingInputHUDMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let drivingInputHUD = context.renderFrameSnapshot?.drivingInputHUD else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingDrivingInputHUDMetalFrame(
            frameIndex: context.frameIndex,
            drivingInputHUD: drivingInputHUD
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

        drivingInputHUDMetalPipeline.encode(
            drivingInputHUD: pendingFrame.drivingInputHUD,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
