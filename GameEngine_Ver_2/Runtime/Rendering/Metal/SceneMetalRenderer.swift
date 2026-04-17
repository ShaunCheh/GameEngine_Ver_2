import CoreGraphics
import Foundation
import Metal

@MainActor
/// Encodes scene content into the host-owned main pass without ever owning
/// drawables or presentation. Stage 0 keeps the implementation on the triangle
/// demo to lock the boundary; later stages replace the encode backend with a
/// mesh/track path while preserving the same pending-frame and encode-only seam.
/// When that happens, missing authored materials must fall back to engine
/// defaults so geometry visibility never depends on optional `.mtl` data.
final class SceneMetalRenderer: MetalComposableRenderer {
    private struct PendingSceneMetalFrame {
        var frameIndex: UInt64
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private let trianglePipeline: TrianglePipeline
    private var pendingFrame: PendingSceneMetalFrame?

    init?(device: MTLDevice) {
        guard let trianglePipeline = TrianglePipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        pendingFrame = PendingSceneMetalFrame(
            frameIndex: context.frameIndex,
            renderFrameSnapshot: context.renderFrameSnapshot
        )
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        // Keep the actual scene data lookup here so future mesh rendering still
        // consumes only immutable frame snapshots plus asset-store state.
        // Stage 2 already introduces `camera + meshInstances` on the snapshot,
        // but this renderer intentionally stays on the legacy triangle fallback
        // until the dedicated mesh pipeline lands in Stage 3.
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
              let triangle = pendingFrame.renderFrameSnapshot?.triangle,
              let sceneViewport = sceneViewport(in: envelope.viewportLayout),
              let clippedViewportRect = clippedViewportRect(
                  rectPxTopLeft: sceneViewport.rectPxTopLeft,
                  drawablePixelSize: envelope.drawablePixelSize
              ),
              let metalViewport = metalViewport(for: clippedViewportRect),
              let scissorRect = scissorRect(for: clippedViewportRect) else {
            return
        }

        encoder.setViewport(metalViewport)
        encoder.setScissorRect(scissorRect)
        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            into: encoder
        )
    }

    func clearColor(matching frameIndex: UInt64) -> RenderClearColor? {
        guard let pendingFrame, pendingFrame.frameIndex == frameIndex else {
            return nil
        }

        return pendingFrame.renderFrameSnapshot?.clearColor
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
}
