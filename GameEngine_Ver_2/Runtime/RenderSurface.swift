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
    var surfacePixelSize: CGSize = .zero
    var drawablePixelSize: CGSize?
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        if surfacePixelSize != .zero {
            return surfacePixelSize
        }

        return CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }

    var resolvedDrawablePixelSize: CGSize {
        if let drawablePixelSize, drawablePixelSize != .zero {
            return drawablePixelSize
        }

        return pixelSize
    }
}

struct PresentationState: Equatable {
    var logicalSize: CGSize = .zero
    var surfacePixelSize: CGSize = .zero
    var drawablePixelSize: CGSize?
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    init() {}

    init(renderSurfaceSnapshot snapshot: RenderSurfaceSnapshot) {
        logicalSize = snapshot.logicalSize
        surfacePixelSize = snapshot.pixelSize
        drawablePixelSize = snapshot.drawablePixelSize
        scale = snapshot.scale
        safeAreaInsets = snapshot.safeAreaInsets
        isVisible = snapshot.isVisible
    }

    var resolvedDrawablePixelSize: CGSize {
        drawablePixelSize ?? surfacePixelSize
    }
}

extension RenderSurfaceSnapshot {
    var presentationState: PresentationState {
        PresentationState(renderSurfaceSnapshot: self)
    }
}

@MainActor
protocol RenderSurfaceProviding: AnyObject {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot
}
