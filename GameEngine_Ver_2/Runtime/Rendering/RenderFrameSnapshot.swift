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

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ]
    )
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
