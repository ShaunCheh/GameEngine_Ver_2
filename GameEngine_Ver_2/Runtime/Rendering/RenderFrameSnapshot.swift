import Foundation

struct RenderTransform2D: Equatable {
    var translationX: Float = 0
    var translationY: Float = 0
    var rotationRadians: Float = 0
    var scaleX: Float = 1
    var scaleY: Float = 1

    static let identity = RenderTransform2D()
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

struct RenderTriangleColor: Equatable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float

    static let accent = RenderTriangleColor(
        red: 0.98,
        green: 0.84,
        blue: 0.28,
        alpha: 1
    )

    var simdValue: SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity
    var color: RenderTriangleColor = .accent

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ]
    )
}

/// Immutable scene data handed from the engine to renderers after simulation
/// has completed for the frame. Stage 0 still carries only the triangle demo,
/// but this boundary is intentionally the place that later expands to camera,
/// car, track, and HUD-facing scene data for the full racing engine.
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    /// Temporary demo primitive used to validate the runtime-to-renderer seam.
    /// Future stages replace this with richer 3D scene content instead of
    /// growing `TriangleDemoEngine` into a permanent gameplay renderer.
    var triangle: RenderTrianglePrimitive? = nil
}
