import CoreGraphics
import Foundation

/// Centralizes viewport-space to logical-space conversion so input overlays and
/// renderer-owned HUD layout resolve the same gameplay bounds from the same
/// presentation + viewport contract instead of maintaining duplicate math.
enum ViewportLayoutGeometry {
    static func resolvedViewport(
        for viewportID: ViewportID,
        in viewportLayout: ViewportLayout
    ) -> ViewportDescriptor? {
        viewportLayout.viewport(for: viewportID) ?? viewportLayout.mainViewport
    }

    static func logicalViewportFrame(
        for viewportID: ViewportID,
        in viewportLayout: ViewportLayout,
        presentation: PresentationState
    ) -> CGRect? {
        guard let viewport = resolvedViewport(for: viewportID, in: viewportLayout) else {
            return nil
        }

        return logicalViewportFrame(for: viewport, presentation: presentation)
    }

    static func logicalViewportFrame(
        for viewport: ViewportDescriptor,
        presentation: PresentationState
    ) -> CGRect? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        guard drawableSize.width > 0,
              drawableSize.height > 0,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0 else {
            return nil
        }

        let logicalPixelsPerDrawableX = presentation.logicalSize.width / drawableSize.width
        let logicalPixelsPerDrawableY = presentation.logicalSize.height / drawableSize.height

        return CGRect(
            x: viewport.rectPxTopLeft.origin.x * logicalPixelsPerDrawableX,
            y: viewport.rectPxTopLeft.origin.y * logicalPixelsPerDrawableY,
            width: viewport.rectPxTopLeft.width * logicalPixelsPerDrawableX,
            height: viewport.rectPxTopLeft.height * logicalPixelsPerDrawableY
        )
    }

    static func effectiveLayoutBounds(
        for viewportID: ViewportID,
        in viewportLayout: ViewportLayout,
        presentation: PresentationState
    ) -> CGRect? {
        guard let viewportFrame = logicalViewportFrame(
            for: viewportID,
            in: viewportLayout,
            presentation: presentation
        ) else {
            return nil
        }

        return effectiveLayoutBounds(
            viewportFrame: viewportFrame,
            presentation: presentation
        )
    }

    static func effectiveLayoutBounds(
        viewportFrame: CGRect,
        presentation: PresentationState
    ) -> CGRect {
        let safeFrame = safeAreaFrame(from: presentation)
        let clippedSafeViewport = viewportFrame.intersection(safeFrame)

        if clippedSafeViewport.width > 0, clippedSafeViewport.height > 0 {
            return clippedSafeViewport
        }

        return viewportFrame
    }

    static func safeAreaFrame(from presentation: PresentationState) -> CGRect {
        let safeArea = presentation.safeAreaInsets
        return CGRect(
            x: safeArea.left,
            y: safeArea.top,
            width: max(
                presentation.logicalSize.width - safeArea.left - safeArea.right,
                0
            ),
            height: max(
                presentation.logicalSize.height - safeArea.top - safeArea.bottom,
                0
            )
        )
    }
}
