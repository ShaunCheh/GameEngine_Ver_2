import CoreGraphics
import Foundation

enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            return singleFullSurfaceLayout(from: presentation)
        case .splitVertical:
            // Stage 1 only formalizes the split-viewport data model. Keep the
            // runtime behavior identical to full-surface rendering until
            // stage 2 implements the real gameplay / controls split geometry.
            return singleFullSurfaceLayout(from: presentation)
        }
    }

    private static func singleFullSurfaceLayout(from presentation: PresentationState) -> ViewportLayout {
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

    private static func normalizedDrawableSize(from presentation: PresentationState) -> CGSize {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return CGSize(
            width: max(drawableSize.width, 0),
            height: max(drawableSize.height, 0)
        )
    }
}
