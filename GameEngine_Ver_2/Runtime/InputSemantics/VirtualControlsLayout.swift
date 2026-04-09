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
        for surface: RenderSurfaceSnapshot,
        handedness: VirtualControlsHandedness = .leftMovementRightActions
    ) -> VirtualControlsLayout {
        let width = max(surface.logicalSize.width, 1)
        let height = max(surface.logicalSize.height, 1)
        let safeArea = surface.safeAreaInsets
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

        let movementCenter = CGPoint(
            x: movementOnLeft
                ? safeArea.left + sideMargin + joystickBaseRadius
                : width - safeArea.right - sideMargin - joystickBaseRadius,
            y: height - safeArea.bottom - bottomMargin - joystickBaseRadius
        )

        let actionsPrimaryCenter = CGPoint(
            x: movementOnLeft
                ? width - safeArea.right - sideMargin - buttonRadius
                : safeArea.left + sideMargin + buttonRadius,
            y: height - safeArea.bottom - bottomMargin - buttonRadius
        )

        let secondaryOffsetX = movementOnLeft ? -buttonRadius * 0.82 : buttonRadius * 0.82
        let secondaryOffsetY = isLandscape ? -buttonRadius * 1.55 : -buttonRadius * 1.75
        let secondaryCenter = CGPoint(
            x: actionsPrimaryCenter.x + secondaryOffsetX,
            y: actionsPrimaryCenter.y + secondaryOffsetY
        )

        let joystickActivationWidth = max(width * 0.45, joystickBaseRadius * 2 + sideMargin * 2)
        let joystickActivationFrame = CGRect(
            x: movementOnLeft ? 0 : width - joystickActivationWidth,
            y: safeArea.top,
            width: joystickActivationWidth,
            height: height - safeArea.top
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

    private static func clamp(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
        Swift.max(minValue, Swift.min(value, maxValue))
    }
}
