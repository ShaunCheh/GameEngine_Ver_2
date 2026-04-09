import CoreGraphics
import Foundation

struct RuntimeInsets: Equatable {
    var top: CGFloat = 0
    var left: CGFloat = 0
    var bottom: CGFloat = 0
    var right: CGFloat = 0

    static let zero = RuntimeInsets()
}

struct RenderSurfaceSnapshot: Equatable {
    var logicalSize: CGSize = .zero
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }
}

@MainActor
protocol RenderSurfaceProviding: AnyObject {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot
}
