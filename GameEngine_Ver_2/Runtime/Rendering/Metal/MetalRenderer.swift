import CoreGraphics
import Foundation
import Metal

@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    private weak var renderTargetProvider: (any MetalRenderTargetProviding)?
    private let metalContext: MetalContext
    private let trianglePipeline: TrianglePipeline

    init?(renderTargetProvider: any MetalRenderTargetProviding) {
        guard let metalContext = MetalContext(device: renderTargetProvider.metalDevice),
              let trianglePipeline = TrianglePipeline(device: metalContext.device) else {
            return nil
        }

        self.renderTargetProvider = renderTargetProvider
        self.metalContext = metalContext
        self.trianglePipeline = trianglePipeline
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
        let triangle = context.renderFrameSnapshot?.triangle
        let drawablePixelSize = presentation.resolvedDrawablePixelSize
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

        encoder.label = "MetalRenderer.MainPass"
        for viewport in viewportLayout.viewports {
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

        commandBuffer.label = "MetalRenderer.CommandBuffer"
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
