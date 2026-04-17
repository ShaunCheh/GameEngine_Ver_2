import CoreGraphics
import Foundation
import Metal
import QuartzCore

@MainActor
/// Owns the only combined onscreen submission path for the host surface.
/// Future mesh scene, HUD, and overlay work may add more encoding here, but
/// they must still converge on this single command buffer / single present seam.
final class CombinedMetalFrameDrawer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private struct PendingCombinedMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
    }

    private weak var drawScheduler: (any MetalDrawScheduling)?
    private let metalContext: MetalContext
    private let sceneRenderer: SceneMetalRenderer
    private let overlayRenderers: [any MetalComposableRenderer]
    private var pendingFrame: PendingCombinedMetalFrame?

    init?(
        deviceProvider: any MetalDeviceProviding,
        drawScheduler: any MetalDrawScheduling,
        sceneRenderer: SceneMetalRenderer,
        overlayRenderers: [any MetalComposableRenderer] = []
    ) {
        guard let metalContext = MetalContext(device: deviceProvider.metalDevice) else {
            return nil
        }

        self.drawScheduler = drawScheduler
        self.metalContext = metalContext
        self.sceneRenderer = sceneRenderer
        self.overlayRenderers = overlayRenderers
    }

    /// Caches the shared presentation envelope and asks the host view to
    /// schedule a draw. Scene and overlay content remain cached inside the
    /// composable renderers that this drawer coordinates.
    func renderFrame(_ context: RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingCombinedMetalFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportLayout: viewportLayout
        )

        logCachedFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportCount: viewportLayout.viewports.count
        )
        drawScheduler?.requestDraw()
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
        sceneRenderer.invalidatePendingFrame()
        for overlayRenderer in overlayRenderers {
            overlayRenderer.invalidatePendingFrame()
        }
    }

    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh MetalRenderTarget that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one. Additional racing-engine
    /// passes should be scheduled inside this host-owned submission path rather
    /// than introducing a second presenter elsewhere in the stack.
    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        guard let pendingFrame else {
            return
        }

        self.pendingFrame = nil

        guard let drawablePixelSize = drawablePixelSize(from: renderTarget),
              matchesDrawableSize(
                  expected: pendingFrame.presentation.resolvedDrawablePixelSize,
                  actual: drawablePixelSize
              ),
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        let clearColor = sceneRenderer.clearColor(matching: pendingFrame.frameIndex) ?? .black
        let renderPassDescriptor = renderTarget.renderPassDescriptor
        guard let colorAttachment = renderPassDescriptor.colorAttachments[0] else {
            return
        }

        colorAttachment.loadAction = .clear
        colorAttachment.storeAction = .store
        colorAttachment.clearColor = MTLClearColor(
            red: clearColor.red,
            green: clearColor.green,
            blue: clearColor.blue,
            alpha: clearColor.alpha
        )

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        encoder.label = "CombinedMetalFrameDrawer.MainPass.\(pendingFrame.frameIndex)"
        let envelope = CombinedMetalFrameEnvelope(
            frameIndex: pendingFrame.frameIndex,
            presentation: pendingFrame.presentation,
            viewportLayout: pendingFrame.viewportLayout,
            drawablePixelSize: drawablePixelSize,
            colorPixelFormat: renderTarget.colorPixelFormat
        )
        sceneRenderer.encodePendingFrame(
            matching: envelope,
            into: encoder
        )
        for overlayRenderer in overlayRenderers {
            overlayRenderer.encodePendingFrame(
                matching: envelope,
                into: encoder
            )
        }
        encoder.endEncoding()

        commandBuffer.label = "CombinedMetalFrameDrawer.CommandBuffer.\(pendingFrame.frameIndex)"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
        logPresentedFrame(
            frameIndex: pendingFrame.frameIndex,
            drawablePixelSize: drawablePixelSize,
            viewportCount: pendingFrame.viewportLayout.viewports.count
        )
    }

    private func drawablePixelSize(from renderTarget: MetalRenderTarget) -> CGSize? {
        let texture = renderTarget.drawable.texture
        let drawablePixelSize = CGSize(
            width: CGFloat(texture.width),
            height: CGFloat(texture.height)
        )
        guard drawablePixelSize.width > 0, drawablePixelSize.height > 0 else {
            return nil
        }

        return drawablePixelSize
    }

    private func matchesDrawableSize(expected: CGSize, actual: CGSize) -> Bool {
        abs(expected.width - actual.width) < 0.5 && abs(expected.height - actual.height) < 0.5
    }

    private func logCachedFrame(
        frameIndex: UInt64,
        presentation: PresentationState,
        viewportCount: Int
    ) {
        guard shouldLog(frameIndex: frameIndex) else {
            return
        }

        let drawableSize = presentation.resolvedDrawablePixelSize
        let fields = [
            "kind=cachedFrame",
            "frame=\(frameIndex)",
            "visible=\(presentation.isVisible)",
            "viewportCount=\(viewportCount)",
            String(format: "drawablePixelSize=(%.1f,%.1f)", drawableSize.width, drawableSize.height)
        ]
        NSLog("[CombinedMetalFrameDrawer] %@", fields.joined(separator: " "))
    }

    private func logPresentedFrame(
        frameIndex: UInt64,
        drawablePixelSize: CGSize,
        viewportCount: Int
    ) {
        guard shouldLog(frameIndex: frameIndex) else {
            return
        }

        let fields = [
            "kind=presentedFrame",
            "frame=\(frameIndex)",
            "viewportCount=\(viewportCount)",
            String(format: "drawablePixelSize=(%.1f,%.1f)", drawablePixelSize.width, drawablePixelSize.height)
        ]
        NSLog("[CombinedMetalFrameDrawer] %@", fields.joined(separator: " "))
    }

    private func shouldLog(frameIndex: UInt64) -> Bool {
        frameIndex <= 5 || frameIndex.isMultiple(of: 120)
    }
}
