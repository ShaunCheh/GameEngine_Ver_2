import Foundation
import Metal

@MainActor
final class SteeringIndicatorMetalRenderer: MetalComposableRenderer {
    private struct PendingSteeringIndicatorMetalFrame {
        var frameIndex: UInt64
        var drivingInputHUD: RenderDrivingInputHUDSnapshot
    }

    private let steeringIndicatorMetalPipeline: SteeringIndicatorMetalPipeline
    private var pendingFrame: PendingSteeringIndicatorMetalFrame?

    init?(device: MTLDevice) {
        guard let steeringIndicatorMetalPipeline = SteeringIndicatorMetalPipeline(device: device) else {
            return nil
        }

        self.steeringIndicatorMetalPipeline = steeringIndicatorMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let drivingInputHUD = context.renderFrameSnapshot?.drivingInputHUD else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingSteeringIndicatorMetalFrame(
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

        steeringIndicatorMetalPipeline.encode(
            drivingInputHUD: pendingFrame.drivingInputHUD,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
