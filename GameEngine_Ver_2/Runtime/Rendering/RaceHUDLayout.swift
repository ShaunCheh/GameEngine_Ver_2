import CoreGraphics
import Foundation

struct RaceHUDResolvedLayout: Equatable {
    var safeAreaFrame: CGRect
    var lapPanelFrame: CGRect
    var timePanelFrame: CGRect
    var restartButtonFrame: CGRect?
}

/// Keeps HUD layout math in one place so the Metal renderer and the overlay
/// input system resolve the same frames from the same snapshot contract.
enum RaceHUDLayoutResolver {
    static func resolve(
        hud: RenderRaceHUDSnapshot,
        presentation: PresentationState
    ) -> RaceHUDResolvedLayout? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0 else {
            return nil
        }

        let safeAreaFrame = makeSafeAreaFrame(from: presentation)
        guard safeAreaFrame.width > 0,
              safeAreaFrame.height > 0 else {
            return nil
        }

        let horizontalMargin = min(max(safeAreaFrame.width * 0.035, 16), 26)
        let topMargin = min(max(safeAreaFrame.height * 0.02, 10), 18)
        let panelHeight = min(max(safeAreaFrame.height * 0.06, 38), 46)

        let maximumPanelWidth = max(safeAreaFrame.width - (horizontalMargin * 2), 0)
        let lapPanelWidth = min(max(maximumPanelWidth * 0.28, 92), min(124, maximumPanelWidth))
        let timePanelWidth = min(max(maximumPanelWidth * 0.42, 152), min(220, maximumPanelWidth))

        let lapPanelFrame = CGRect(
            x: safeAreaFrame.minX + horizontalMargin,
            y: safeAreaFrame.minY + topMargin,
            width: lapPanelWidth,
            height: panelHeight
        )
        let timePanelFrame = CGRect(
            x: safeAreaFrame.midX - (timePanelWidth * 0.5),
            y: safeAreaFrame.minY + topMargin,
            width: timePanelWidth,
            height: panelHeight
        )
        let restartButtonFrame = hud.restartButton.map { restartButton in
            resolve(
                normalizedFrame: restartButton.normalizedSafeAreaFrame,
                in: safeAreaFrame
            )
        }

        return RaceHUDResolvedLayout(
            safeAreaFrame: safeAreaFrame,
            lapPanelFrame: lapPanelFrame.integral,
            timePanelFrame: timePanelFrame.integral,
            restartButtonFrame: restartButtonFrame?.integral
        )
    }

    private static func makeSafeAreaFrame(from presentation: PresentationState) -> CGRect {
        CGRect(
            x: presentation.safeAreaInsets.left,
            y: presentation.safeAreaInsets.top,
            width: max(
                presentation.logicalSize.width
                    - presentation.safeAreaInsets.left
                    - presentation.safeAreaInsets.right,
                0
            ),
            height: max(
                presentation.logicalSize.height
                    - presentation.safeAreaInsets.top
                    - presentation.safeAreaInsets.bottom,
                0
            )
        )
    }

    private static func resolve(
        normalizedFrame: RenderNormalizedRect,
        in safeAreaFrame: CGRect
    ) -> CGRect {
        let width = CGFloat(normalizedFrame.width) * safeAreaFrame.width
        let height = CGFloat(normalizedFrame.height) * safeAreaFrame.height
        let originX = safeAreaFrame.minX + (CGFloat(normalizedFrame.x) * safeAreaFrame.width)
        let originY = safeAreaFrame.minY + (CGFloat(normalizedFrame.y) * safeAreaFrame.height)
        let rawFrame = CGRect(x: originX, y: originY, width: width, height: height)

        let minimumWidth = min(max(safeAreaFrame.width * 0.18, 132), safeAreaFrame.width)
        let minimumHeight = min(max(safeAreaFrame.height * 0.07, 48), safeAreaFrame.height)
        let resolvedWidth = min(max(rawFrame.width, minimumWidth), safeAreaFrame.width)
        let resolvedHeight = min(max(rawFrame.height, minimumHeight), safeAreaFrame.height)
        let clampedOriginX = min(
            max(rawFrame.minX, safeAreaFrame.minX),
            safeAreaFrame.maxX - resolvedWidth
        )
        let clampedOriginY = min(
            max(rawFrame.minY, safeAreaFrame.minY),
            safeAreaFrame.maxY - resolvedHeight
        )

        return CGRect(
            x: clampedOriginX,
            y: clampedOriginY,
            width: resolvedWidth,
            height: resolvedHeight
        )
    }
}
