import CoreGraphics
import Foundation
import Metal

@MainActor
/// Encodes scene content into the host-owned main pass without ever owning
/// drawables or presentation. Stage 3 upgrades the primary path to indexed mesh
/// rendering plus depth, but the renderer still stays an encode-only seam so
/// host views keep sole ownership of drawables and `present`. Missing authored
/// materials continue to fall back to engine defaults through `MeshAssetStore`
/// instead of turning visibility into a bundle-authoring concern.
final class SceneMetalRenderer: MetalComposableRenderer {
    private struct PendingSceneMetalFrame {
        var frameIndex: UInt64
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let trajectoryPredictionPipeline: TrajectoryPredictionPipeline
    private let meshAssetStore: MeshAssetStore
    private var pendingFrame: PendingSceneMetalFrame?

    init?(
        device: MTLDevice,
        assetCatalogResult: Result<MeshAssetCatalog, Error>
    ) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device),
              let trajectoryPredictionPipeline = TrajectoryPredictionPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        self.trajectoryPredictionPipeline = trajectoryPredictionPipeline
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        pendingFrame = PendingSceneMetalFrame(
            frameIndex: context.frameIndex,
            renderFrameSnapshot: context.renderFrameSnapshot
        )

        if let renderFrameSnapshot = context.renderFrameSnapshot {
            prepareAssets(for: renderFrameSnapshot)
        }
    }

    func invalidatePendingFrame() {
        pendingFrame = nil
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        // Scene encode still consumes only immutable frame snapshots plus
        // renderer-owned GPU resources. That boundary lets future multi-car,
        // track, and extra-pass work expand inside the renderer stack without
        // giving gameplay or host views direct access to Metal draw state.
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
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

        let renderFrameSnapshot = pendingFrame.renderFrameSnapshot

        if let renderFrameSnapshot,
           let camera = renderFrameSnapshot.camera,
           shouldEncodeScene(renderFrameSnapshot) {
            encodeScene(
                renderFrameSnapshot: renderFrameSnapshot,
                camera: camera,
                viewportRectPxTopLeft: clippedViewportRect,
                colorPixelFormat: envelope.colorPixelFormat,
                depthStencilPixelFormat: envelope.depthStencilPixelFormat,
                into: encoder
            )
            return
        }

        guard let triangle = renderFrameSnapshot?.triangle else {
            return
        }

        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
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

    private func prepareAssets(for renderFrameSnapshot: RenderFrameSnapshot) {
        for meshInstance in renderFrameSnapshot.meshInstances {
            meshAssetStore.prepareAsset(id: meshInstance.assetID)
        }
    }

    private func shouldEncodeScene(_ renderFrameSnapshot: RenderFrameSnapshot) -> Bool {
        !renderFrameSnapshot.meshInstances.isEmpty
            || renderFrameSnapshot.predictedTrajectory != nil
    }

    /// Scene encoding stays separate from frame scheduling and present so the
    /// same renderer can absorb more mesh instances and scene-space primitives
    /// without changing runtime-facing frame contracts or host-owned
    /// presentation rules.
    private func encodeScene(
        renderFrameSnapshot: RenderFrameSnapshot,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        if !renderFrameSnapshot.meshInstances.isEmpty {
            encodeMeshScene(
                renderFrameSnapshot: renderFrameSnapshot,
                camera: camera,
                viewportRectPxTopLeft: viewportRectPxTopLeft,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }

        if let predictedTrajectory = renderFrameSnapshot.predictedTrajectory {
            encodePredictedTrajectory(
                predictedTrajectory: predictedTrajectory,
                camera: camera,
                viewportRectPxTopLeft: viewportRectPxTopLeft,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }

    /// Mesh scene encoding stays separate from the shared scene orchestration so
    /// later scene content such as predicted trajectories can be layered after
    /// depth-writing mesh draws while reusing the same viewport and pass.
    private func encodeMeshScene(
        renderFrameSnapshot: RenderFrameSnapshot,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        for meshInstance in renderFrameSnapshot.meshInstances {
            guard let meshAsset = meshAssetStore.asset(for: meshInstance.assetID) else {
                continue
            }

            meshPipeline.encode(
                meshAsset: meshAsset,
                meshInstance: meshInstance,
                camera: camera,
                viewportRectPxTopLeft: viewportRectPxTopLeft,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }

    private func encodePredictedTrajectory(
        predictedTrajectory: RenderPredictedTrajectorySnapshot,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        trajectoryPredictionPipeline.encode(
            predictedTrajectory: predictedTrajectory,
            camera: camera,
            viewportRectPxTopLeft: viewportRectPxTopLeft,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }
}
