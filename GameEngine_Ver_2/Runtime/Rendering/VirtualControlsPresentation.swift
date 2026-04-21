import CoreGraphics
import Foundation

struct VirtualAxisSliderState: Equatable {
    var kind: VirtualAxisKind
    var touchID: Int?
    var value: CGFloat = 0
    var thumbCenter: CGPoint = .zero
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false

    init(
        kind: VirtualAxisKind,
        touchID: Int? = nil,
        value: CGFloat = 0,
        thumbCenter: CGPoint = .zero,
        isActive: Bool = false,
        pressedThisFrame: Bool = false,
        releasedThisFrame: Bool = false
    ) {
        self.kind = kind
        self.touchID = touchID
        self.value = value
        self.thumbCenter = thumbCenter
        self.isActive = isActive
        self.pressedThisFrame = pressedThisFrame
        self.releasedThisFrame = releasedThisFrame
    }
}

struct VirtualControlButtonState: Equatable {
    var kind: VirtualControlButtonKind
    var touchID: Int?
    var isPressed = false
    var pressedThisFrame = false
    var releasedThisFrame = false

    init(kind: VirtualControlButtonKind) {
        self.kind = kind
    }
}

struct SliderVirtualControlsPresentation: Equatable {
    var layout: VirtualControlsLayout
    var axes: [VirtualAxisKind: VirtualAxisSliderState] = [:]
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = [:]

    var isVisible: Bool {
        !layout.axisSliderLayouts.isEmpty || !layout.buttonLayouts.isEmpty
    }

    func axisState(for kind: VirtualAxisKind) -> VirtualAxisSliderState {
        guard let axisState = axes[kind] else {
            return VirtualAxisSliderState(kind: kind, value: kind.neutralValue)
        }
        return axisState
    }

    func buttonState(for kind: VirtualControlButtonKind) -> VirtualControlButtonState {
        buttons[kind] ?? VirtualControlButtonState(kind: kind)
    }
}

struct TouchpadVirtualControlsPresentation: Equatable {
    var padFrame: CGRect
    var anchorPoint: CGPoint? = nil
    var currentPoint: CGPoint? = nil
    var steeringValue: CGFloat = 0
    var throttleValue: CGFloat = 0

    var isVisible: Bool {
        padFrame.width > 0 && padFrame.height > 0
    }

    var isActive: Bool {
        anchorPoint != nil && currentPoint != nil
    }

    var activityMagnitude: CGFloat {
        max(abs(steeringValue), throttleValue)
    }

    func clampedAnchorPoint(inset margin: CGFloat) -> CGPoint? {
        guard let anchorPoint else {
            return nil
        }
        return anchorPoint.clamped(to: indicatorBounds(inset: margin))
    }

    func clampedCurrentPoint(inset margin: CGFloat) -> CGPoint? {
        guard let currentPoint else {
            return nil
        }
        return currentPoint.clamped(to: indicatorBounds(inset: margin))
    }

    private func indicatorBounds(inset margin: CGFloat) -> CGRect {
        let insetX = min(max(margin, 0), max(padFrame.width * 0.5 - 1, 0))
        let insetY = min(max(margin, 0), max(padFrame.height * 0.5 - 1, 0))
        let insetFrame = padFrame.insetBy(dx: insetX, dy: insetY)
        guard insetFrame.width > 0, insetFrame.height > 0 else {
            return padFrame
        }
        return insetFrame
    }
}

enum VirtualControlsPresentation: Equatable {
    case hidden
    case sliders(SliderVirtualControlsPresentation)
    case touchpad(TouchpadVirtualControlsPresentation)

    var isVisible: Bool {
        switch self {
        case .hidden:
            return false
        case .sliders(let presentation):
            return presentation.isVisible
        case .touchpad(let presentation):
            return presentation.isVisible
        }
    }
}

extension CGPoint {
    fileprivate func clamped(to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(x, rect.minX), rect.maxX),
            y: min(max(y, rect.minY), rect.maxY)
        )
    }
}
