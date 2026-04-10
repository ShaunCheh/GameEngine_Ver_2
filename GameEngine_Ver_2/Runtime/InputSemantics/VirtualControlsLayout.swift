import CoreGraphics
import Foundation

enum VirtualControlsHandedness: String {
    case leftMovementRightActions
    case rightMovementLeftActions
}

enum VirtualControlButtonKind: String, CaseIterable, Hashable {
    case primary
    case secondary

    var displayLabel: String {
        switch self {
        case .primary:
            return "A"
        case .secondary:
            return "B"
        }
    }
}

struct VirtualControlButtonLayout: Equatable {
    var kind: VirtualControlButtonKind
    var center: CGPoint
    var radius: CGFloat
    var hitRadius: CGFloat
}

struct VirtualControlsLayout: Equatable {
    var handedness: VirtualControlsHandedness
    var joystickBaseCenter: CGPoint
    var joystickBaseRadius: CGFloat
    var joystickKnobRadius: CGFloat
    var joystickActivationFrame: CGRect
    var buttonLayouts: [VirtualControlButtonLayout]

    func buttonLayout(for kind: VirtualControlButtonKind) -> VirtualControlButtonLayout? {
        buttonLayouts.first(where: { $0.kind == kind })
    }

    static func make(
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        viewportID: ViewportID = .main,
        handedness: VirtualControlsHandedness = .leftMovementRightActions
    ) -> VirtualControlsLayout? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              presentation.resolvedDrawablePixelSize.width > 0,
              presentation.resolvedDrawablePixelSize.height > 0,
              let viewport = viewportLayout.viewport(for: viewportID) ?? viewportLayout.mainViewport,
              let viewportFrame = logicalViewportFrame(
                  for: viewport,
                  presentation: presentation
              ) else {
            return nil
        }

        let layoutBounds = effectiveLayoutBounds(
            viewportFrame: viewportFrame,
            presentation: presentation
        )
        let width = max(layoutBounds.width, 1)
        let height = max(layoutBounds.height, 1)
        let isLandscape = width >= height
        let shorterEdge = min(width, height)

        let joystickBaseRadius = clamp(
            shorterEdge * (isLandscape ? 0.16 : 0.18),
            min: 56,
            max: 92
        )
        let joystickKnobRadius = clamp(
            joystickBaseRadius * 0.42,
            min: 24,
            max: 40
        )
        let buttonRadius = clamp(
            joystickBaseRadius * 0.72,
            min: 38,
            max: 68
        )
        let sideMargin = max(shorterEdge * 0.05, 24)
        let bottomMargin = max(shorterEdge * 0.05, 24)
        let movementOnLeft = handedness == .leftMovementRightActions

        let proposedMovementCenter = CGPoint(
            x: movementOnLeft
                ? layoutBounds.minX + sideMargin + joystickBaseRadius
                : layoutBounds.maxX - sideMargin - joystickBaseRadius,
            y: layoutBounds.maxY - bottomMargin - joystickBaseRadius
        )
        let movementCenter = clampedCenter(
            proposedMovementCenter,
            radius: joystickBaseRadius,
            within: layoutBounds
        )

        let proposedActionsPrimaryCenter = CGPoint(
            x: movementOnLeft
                ? layoutBounds.maxX - sideMargin - buttonRadius
                : layoutBounds.minX + sideMargin + buttonRadius,
            y: layoutBounds.maxY - bottomMargin - buttonRadius
        )
        let actionsPrimaryCenter = clampedCenter(
            proposedActionsPrimaryCenter,
            radius: buttonRadius,
            within: layoutBounds
        )

        let secondaryOffsetX = movementOnLeft ? -buttonRadius * 0.82 : buttonRadius * 0.82
        let secondaryOffsetY = isLandscape ? -buttonRadius * 1.55 : -buttonRadius * 1.75
        let proposedSecondaryCenter = CGPoint(
            x: actionsPrimaryCenter.x + secondaryOffsetX,
            y: actionsPrimaryCenter.y + secondaryOffsetY
        )
        let secondaryCenter = clampedCenter(
            proposedSecondaryCenter,
            radius: buttonRadius,
            within: layoutBounds
        )

        let joystickActivationWidth = min(
            layoutBounds.width,
            max(width * 0.45, joystickBaseRadius * 2 + sideMargin * 2)
        )
        let joystickActivationFrame = CGRect(
            x: movementOnLeft ? layoutBounds.minX : layoutBounds.maxX - joystickActivationWidth,
            y: layoutBounds.minY,
            width: joystickActivationWidth,
            height: layoutBounds.height
        )

        return VirtualControlsLayout(
            handedness: handedness,
            joystickBaseCenter: movementCenter,
            joystickBaseRadius: joystickBaseRadius,
            joystickKnobRadius: joystickKnobRadius,
            joystickActivationFrame: joystickActivationFrame,
            buttonLayouts: [
                VirtualControlButtonLayout(
                    kind: .primary,
                    center: actionsPrimaryCenter,
                    radius: buttonRadius,
                    hitRadius: buttonRadius * 1.08
                ),
                VirtualControlButtonLayout(
                    kind: .secondary,
                    center: secondaryCenter,
                    radius: buttonRadius,
                    hitRadius: buttonRadius * 1.08
                )
            ]
        )
    }

    private static func logicalViewportFrame(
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

    private static func effectiveLayoutBounds(
        viewportFrame: CGRect,
        presentation: PresentationState
    ) -> CGRect {
        let safeArea = presentation.safeAreaInsets
        let safeFrame = CGRect(
            x: safeArea.left,
            y: safeArea.top,
            width: max(presentation.logicalSize.width - safeArea.left - safeArea.right, 0),
            height: max(presentation.logicalSize.height - safeArea.top - safeArea.bottom, 0)
        )
        let clippedSafeViewport = viewportFrame.intersection(safeFrame)

        if clippedSafeViewport.width > 0, clippedSafeViewport.height > 0 {
            return clippedSafeViewport
        }

        return viewportFrame
    }

    private static func clampedCenter(
        _ center: CGPoint,
        radius: CGFloat,
        within bounds: CGRect
    ) -> CGPoint {
        let minX = bounds.minX + radius
        let maxX = bounds.maxX - radius
        let minY = bounds.minY + radius
        let maxY = bounds.maxY - radius

        let resolvedX = minX <= maxX ? clamp(center.x, min: minX, max: maxX) : bounds.midX
        let resolvedY = minY <= maxY ? clamp(center.y, min: minY, max: maxY) : bounds.midY
        return CGPoint(x: resolvedX, y: resolvedY)
    }

    private static func clamp(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
        Swift.max(minValue, Swift.min(value, maxValue))
    }
}
