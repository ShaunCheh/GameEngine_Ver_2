import CoreGraphics
import Foundation
import Metal

@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    private weak var renderTargetProvider: (any MetalRenderTargetProviding)?
    private let metalContext: MetalContext

    init?(renderTargetProvider: any MetalRenderTargetProviding) {
        guard let metalContext = MetalContext(device: renderTargetProvider.metalDevice) else {
            return nil
        }

        self.renderTargetProvider = renderTargetProvider
        self.metalContext = metalContext
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let renderTargetProvider,
              let presentation = context.presentation,
              presentation.isVisible,
              let viewportLayout = context.viewportLayout,
              !viewportLayout.viewports.isEmpty,
              let renderTarget = renderTargetProvider.currentMetalRenderTarget(),
              let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
            return
        }

        let clearColor = context.renderFrameSnapshot?.clearColor ?? .black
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

        encoder.label = "MetalRenderer.ClearPass"
        for viewport in viewportLayout.viewports {
            guard let metalViewport = metalViewport(
                for: viewport.rectPxTopLeft,
                drawablePixelSize: presentation.resolvedDrawablePixelSize
            ), let scissorRect = scissorRect(
                for: viewport.rectPxTopLeft,
                drawablePixelSize: presentation.resolvedDrawablePixelSize
            ) else {
                continue
            }

            encoder.setViewport(metalViewport)
            encoder.setScissorRect(scissorRect)
        }
        encoder.endEncoding()

        commandBuffer.label = "MetalRenderer.CommandBuffer"
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }

    private func metalViewport(
        for rectPxTopLeft: CGRect,
        drawablePixelSize: CGSize
    ) -> MTLViewport? {
        let clippedRect = clippedViewportRect(
            rectPxTopLeft: rectPxTopLeft,
            drawablePixelSize: drawablePixelSize
        )
        guard clippedRect.width > 0, clippedRect.height > 0 else {
            return nil
        }

        let metalY = Double(drawablePixelSize.height - clippedRect.maxY)
        return MTLViewport(
            originX: Double(clippedRect.origin.x),
            originY: metalY,
            width: Double(clippedRect.width),
            height: Double(clippedRect.height),
            znear: 0,
            zfar: 1
        )
    }

    private func scissorRect(
        for rectPxTopLeft: CGRect,
        drawablePixelSize: CGSize
    ) -> MTLScissorRect? {
        let clippedRect = clippedViewportRect(
            rectPxTopLeft: rectPxTopLeft,
            drawablePixelSize: drawablePixelSize
        ).integral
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
    ) -> CGRect {
        let drawableBounds = CGRect(origin: .zero, size: drawablePixelSize)
        return rectPxTopLeft.intersection(drawableBounds)
    }
}
