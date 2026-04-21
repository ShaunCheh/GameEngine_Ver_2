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

enum VirtualControlsPresentation: Equatable {
    case hidden
    case sliders(SliderVirtualControlsPresentation)

    var isVisible: Bool {
        switch self {
        case .hidden:
            return false
        case .sliders(let presentation):
            return presentation.isVisible
        }
    }
}
