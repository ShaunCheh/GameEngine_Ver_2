import CoreGraphics
import Foundation
import Metal
import QuartzCore

@MainActor
// Stage 0 keeps the existing combined implementation in place so platform
// assembly can switch to the final host-facing drawer name before the real
// renderer split lands in later stages.
final class MetalRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private struct PendingMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private weak var drawScheduler: (any MetalDrawScheduling)?
    private let metalContext: MetalContext
    private let trianglePipeline: TrianglePipeline
    private let virtualControlsMetalRenderer: VirtualControlsMetalRenderer
    private var pendingFrame: PendingMetalFrame?
    private var isVirtualControlsOverlayEnabled = false

    init?(
        deviceProvider: any MetalDeviceProviding,
        drawScheduler: any MetalDrawScheduling
    ) {
        guard let metalContext = MetalContext(device: deviceProvider.metalDevice),
              let trianglePipeline = TrianglePipeline(device: metalContext.device),
              let virtualControlsMetalRenderer = VirtualControlsMetalRenderer(device: metalContext.device) else {
            return nil
        }

        self.drawScheduler = drawScheduler
        self.metalContext = metalContext
        self.trianglePipeline = trianglePipeline
        self.virtualControlsMetalRenderer = virtualControlsMetalRenderer
    }

    /// Caches the latest scene frame snapshot and asks the host view to
    /// schedule a draw. During the stage-3 transition this type delegates the
    /// Metal virtual-controls cache/encode work to VirtualControlsMetalRenderer
    /// so the old presenter path can keep working until platform assembly
    /// switches fully to CombinedMetalFrameDrawer in the next stage.
    func renderFrame(_ context: RuntimeFrameContext) {
        guard let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty else {
            pendingFrame = nil
            virtualControlsMetalRenderer.invalidatePendingFrame()
            return
        }

        pendingFrame = PendingMetalFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportLayout: viewportLayout,
            renderFrameSnapshot: context.renderFrameSnapshot
        )
        if isVirtualControlsOverlayEnabled {
            virtualControlsMetalRenderer.renderFrame(context)
        } else {
            virtualControlsMetalRenderer.invalidatePendingFrame()
        }

        logCachedFrame(
            frameIndex: context.frameIndex,
            presentation: presentation,
            viewportCount: viewportLayout.viewports.count
        )
        drawScheduler?.requestDraw()
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
        virtualControlsMetalRenderer.invalidatePendingFrame()
    }

    func setVirtualControlsOverlayEnabled(_ isEnabled: Bool) {
        isVirtualControlsOverlayEnabled = isEnabled
        if !isEnabled {
            virtualControlsMetalRenderer.invalidatePendingFrame()
        }
    }

    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh `MetalRenderTarget` that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one.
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

        let clearColor = pendingFrame.renderFrameSnapshot?.clearColor ?? .black
        let triangle = pendingFrame.renderFrameSnapshot?.triangle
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
        let envelope = CombinedMetalFrameEnvelope(
            frameIndex: pendingFrame.frameIndex,
            presentation: pendingFrame.presentation,
            viewportLayout: pendingFrame.viewportLayout,
            drawablePixelSize: drawablePixelSize,
            colorPixelFormat: renderTarget.colorPixelFormat
        )
        if let triangle,
           let sceneViewport = sceneViewport(in: pendingFrame.viewportLayout),
           let clippedViewportRect = clippedViewportRect(
               rectPxTopLeft: sceneViewport.rectPxTopLeft,
               drawablePixelSize: drawablePixelSize
           ), let metalViewport = metalViewport(
               for: clippedViewportRect
           ), let scissorRect = scissorRect(
               for: clippedViewportRect
           ) {
            encoder.setViewport(metalViewport)
            encoder.setScissorRect(scissorRect)
            trianglePipeline.encode(
                triangle: triangle,
                viewportRectPxTopLeft: clippedViewportRect,
                colorPixelFormat: renderTarget.colorPixelFormat,
                into: encoder
            )
        }
        // The legacy presenter path still reuses the extracted
        // VirtualControlsMetalRenderer so stage 3 can split the Metal overlay
        // responsibilities before stage 4 rewires iOS assembly to the new
        // CombinedMetalFrameDrawer composition model.
        if isVirtualControlsOverlayEnabled {
            virtualControlsMetalRenderer.encodePendingFrame(
                matching: envelope,
                into: encoder
            )
        }
        encoder.endEncoding()

        commandBuffer.label = "MetalRenderer.CommandBuffer.\(pendingFrame.frameIndex)"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
        logPresentedFrame(
            frameIndex: pendingFrame.frameIndex,
            drawablePixelSize: drawablePixelSize,
            viewportCount: pendingFrame.viewportLayout.viewports.count
        )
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

    private func sceneViewport(in viewportLayout: ViewportLayout) -> ViewportDescriptor? {
        viewportLayout.viewport(for: .gameplay) ?? viewportLayout.mainViewport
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
        NSLog("[MetalRenderer] %@", fields.joined(separator: " "))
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
        NSLog("[MetalRenderer] %@", fields.joined(separator: " "))
    }

    private func shouldLog(frameIndex: UInt64) -> Bool {
        frameIndex <= 5 || frameIndex.isMultiple(of: 120)
    }
}
