import CoreGraphics
import Foundation
import Metal

@MainActor
final class MetalRenderer: RuntimeFrameRenderer, MetalFrameDrawing {
    private struct PendingMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private weak var drawScheduler: (any MetalDrawScheduling)?
    private let metalContext: MetalContext
    private let trianglePipeline: TrianglePipeline
    private var pendingFrame: PendingMetalFrame?

    init?(
        deviceProvider: any MetalDeviceProviding,
        drawScheduler: any MetalDrawScheduling
    ) {
        guard let metalContext = MetalContext(device: deviceProvider.metalDevice),
              let trianglePipeline = TrianglePipeline(device: metalContext.device) else {
            return nil
        }

        self.drawScheduler = drawScheduler
        self.metalContext = metalContext
        self.trianglePipeline = trianglePipeline
    }

    /// Caches the latest frame snapshot and asks the host view to schedule a draw.
    /// This method intentionally does not touch drawables or present anything,
    /// so runtime code cannot bypass the host-controlled `MTKView` lifecycle.
    func renderFrame(_ context: RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingMetalFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportLayout: viewportLayout,
            renderFrameSnapshot: context.renderFrameSnapshot
        )

        drawScheduler?.requestDraw()
    }

    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh `MetalRenderTarget` that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one.
    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        guard let pendingFrame,
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        let clearColor = pendingFrame.renderFrameSnapshot?.clearColor ?? .black
        let triangle = pendingFrame.renderFrameSnapshot?.triangle
        let drawablePixelSize = pendingFrame.presentation.resolvedDrawablePixelSize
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

        encoder.label = "MetalRenderer.MainPass.\(pendingFrame.frameIndex)"
        for viewport in pendingFrame.viewportLayout.viewports {
            guard let clippedViewportRect = clippedViewportRect(
                rectPxTopLeft: viewport.rectPxTopLeft,
                drawablePixelSize: drawablePixelSize
            ), let metalViewport = metalViewport(
                for: clippedViewportRect
            ), let scissorRect = scissorRect(
                for: clippedViewportRect
            ) else {
                continue
            }

            encoder.setViewport(metalViewport)
            encoder.setScissorRect(scissorRect)

            if let triangle {
                trianglePipeline.encode(
                    triangle: triangle,
                    viewportRectPxTopLeft: clippedViewportRect,
                    colorPixelFormat: renderTarget.colorPixelFormat,
                    into: encoder
                )
            }
        }
        encoder.endEncoding()

        commandBuffer.label = "MetalRenderer.CommandBuffer.\(pendingFrame.frameIndex)"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }

    private func metalViewport(for clippedRect: CGRect) -> MTLViewport? {
        guard clippedRect.width > 0, clippedRect.height > 0 else {
            return nil
        }

        return MTLViewport(
            originX: Double(clippedRect.origin.x),
            originY: Double(clippedRect.origin.y),
            width: Double(clippedRect.width),
            height: Double(clippedRect.height),
            znear: 0,
            zfar: 1
        )
    }

    private func scissorRect(for clippedRect: CGRect) -> MTLScissorRect? {
        let clippedRect = clippedRect.integral
        guard clippedRect.width > 0, clippedRect.height > 0 else {
            return nil
        }

        let originX = max(clippedRect.origin.x.rounded(.down), 0)
        let originY = max(clippedRect.origin.y.rounded(.down), 0)
        let width = max(clippedRect.width.rounded(.down), 0)
        let height = max(clippedRect.height.rounded(.down), 0)

        return MTLScissorRect(
            x: Int(originX),
            y: Int(originY),
            width: Int(width),
            height: Int(height)
        )
    }

    private func clippedViewportRect(
        rectPxTopLeft: CGRect,
        drawablePixelSize: CGSize
    ) -> CGRect? {
        let drawableBounds = CGRect(origin: .zero, size: drawablePixelSize)
        let clippedRect = rectPxTopLeft.intersection(drawableBounds)
        guard clippedRect.width > 0, clippedRect.height > 0 else {
            return nil
        }

        return clippedRect
    }
}
