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
        case .splitVertical(let configuration):
            return splitVerticalLayout(from: presentation, configuration: configuration)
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

    private static func splitVerticalLayout(
        from presentation: PresentationState,
        configuration: SplitVerticalViewportConfiguration
    ) -> ViewportLayout {
        let drawableSize = normalizedDrawableSize(from: presentation)
        let drawableWidth = drawableSize.width.rounded(.down)
        let drawableHeight = drawableSize.height.rounded(.down)

        let safeTop = safeInsetTopPx(from: presentation, drawableHeight: drawableHeight)
        let safeBottom = safeInsetBottomPx(
            from: presentation,
            drawableHeight: drawableHeight,
            safeTop: safeTop
        )
        let safeContentHeight = max(drawableHeight - safeTop - safeBottom, 0)

        let clampedRatio = clamp(configuration.gameplayHeightRatio, min: 0, max: 1)
        let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
            from: presentation,
            drawableHeight: drawableHeight
        )
        let minimumControlsHeight = minimumPixelHeight(
            logicalHeight: configuration.minimumControlsHeight,
            pixelsPerLogicalPointY: pixelsPerLogicalPointY,
            maxHeight: safeContentHeight
        )
        let maximumGameplayHeight = max(safeContentHeight - minimumControlsHeight, 0)
        let minimumGameplayHeight = minimumPixelHeight(
            logicalHeight: configuration.minimumGameplayHeight,
            pixelsPerLogicalPointY: pixelsPerLogicalPointY,
            maxHeight: maximumGameplayHeight
        )

        let desiredGameplayHeight = clamp(
            (safeContentHeight * clampedRatio).rounded(.toNearestOrAwayFromZero),
            min: 0,
            max: maximumGameplayHeight
        )
        let gameplaySafeHeight = max(desiredGameplayHeight, minimumGameplayHeight)
        let gameplayViewportHeight = safeTop + gameplaySafeHeight
        let controlsViewportOriginY = gameplayViewportHeight
        let controlsViewportHeight = max(drawableHeight - controlsViewportOriginY, 0)

        return ViewportLayout(
            presentationPixelSize: drawableSize,
            viewports: [
                ViewportDescriptor(
                    id: .gameplay,
                    rectPxTopLeft: CGRect(
                        x: 0,
                        y: 0,
                        width: drawableWidth,
                        height: gameplayViewportHeight
                    )
                ),
                ViewportDescriptor(
                    id: .virtualControls,
                    rectPxTopLeft: CGRect(
                        x: 0,
                        y: controlsViewportOriginY,
                        width: drawableWidth,
                        height: controlsViewportHeight
                    )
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

    private static func drawablePixelsPerLogicalPointY(
        from presentation: PresentationState,
        drawableHeight: CGFloat
    ) -> CGFloat {
        guard drawableHeight > 0, presentation.logicalSize.height > 0 else {
            return 0
        }

        return drawableHeight / presentation.logicalSize.height
    }

    private static func safeInsetTopPx(
        from presentation: PresentationState,
        drawableHeight: CGFloat
    ) -> CGFloat {
        let rawInset = max(presentation.safeAreaInsets.top, 0)
        let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
            from: presentation,
            drawableHeight: drawableHeight
        )
        return min((rawInset * pixelsPerLogicalPointY).rounded(.up), drawableHeight)
    }

    private static func safeInsetBottomPx(
        from presentation: PresentationState,
        drawableHeight: CGFloat,
        safeTop: CGFloat
    ) -> CGFloat {
        let rawInset = max(presentation.safeAreaInsets.bottom, 0)
        let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
            from: presentation,
            drawableHeight: drawableHeight
        )
        let remainingHeight = max(drawableHeight - safeTop, 0)
        return min((rawInset * pixelsPerLogicalPointY).rounded(.up), remainingHeight)
    }

    private static func minimumPixelHeight(
        logicalHeight: CGFloat,
        pixelsPerLogicalPointY: CGFloat,
        maxHeight: CGFloat
    ) -> CGFloat {
        guard logicalHeight > 0, pixelsPerLogicalPointY > 0, maxHeight > 0 else {
            return 0
        }

        return min((logicalHeight * pixelsPerLogicalPointY).rounded(.up), maxHeight)
    }

    private static func clamp(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
        Swift.max(minValue, Swift.min(value, maxValue))
    }
}
