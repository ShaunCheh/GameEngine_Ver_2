import CoreGraphics
import Foundation

enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            let drawableSize = normalizedDrawableSize(from: presentation)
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

    private static func normalizedDrawableSize(from presentation: PresentationState) -> CGSize {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return CGSize(
            width: max(drawableSize.width, 0),
            height: max(drawableSize.height, 0)
        )
    }
}
