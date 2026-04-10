import CoreGraphics
import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
}

struct ViewportDescriptor: Equatable {
    var id: ViewportID
    var rectPxTopLeft: CGRect
}

struct ViewportLayout: Equatable {
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]

    static func singleFullSurface(for presentation: PresentationState) -> ViewportLayout {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return ViewportLayout(
            presentationPixelSize: drawableSize,
            viewports: [
                ViewportDescriptor(
                    id: .main,
                    rectPxTopLeft: CGRect(origin: .zero, size: drawableSize)
                )
            ]
        )
    }
}

struct RenderClearColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    static let black = RenderClearColor(red: 0, green: 0, blue: 0, alpha: 1)
}

struct RenderTriangleVertex: Equatable {
    var x: Float
    var y: Float
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var rotationRadians: Float

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ],
        rotationRadians: 0
    )
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    // Consumers can rewrite gameplayInput and attach higher-level semantics.
    func processFrameInput(_ context: inout RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}

@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    func renderFrame(_ context: RuntimeFrameContext) {
        let _ = context.presentation
        let _ = context.viewportLayout
        let _ = context.renderFrameSnapshot
    }
}
