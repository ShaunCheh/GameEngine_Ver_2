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

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var layout: VirtualControlsLayout?
    var axes: [VirtualAxisKind: VirtualAxisSliderState] = [:]
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = [:]
    var consumedTouchIds: Set<Int> = []

    var isAnyControlActive: Bool {
        axes.values.contains(where: { $0.isActive })
            || buttons.values.contains(where: { $0.isPressed })
    }

    func axisState(for kind: VirtualAxisKind) -> VirtualAxisSliderState {
        guard let axisState = axes[kind] else {
            return VirtualAxisSliderState(kind: kind, value: kind.neutralValue)
        }
        return axisState
    }

    func axisValue(for kind: VirtualAxisKind) -> CGFloat {
        axisState(for: kind).value
    }

    func buttonState(for kind: VirtualControlButtonKind) -> VirtualControlButtonState {
        buttons[kind] ?? VirtualControlButtonState(kind: kind)
    }

    static let disabled = VirtualControlsState()

    static func idle(layout: VirtualControlsLayout) -> VirtualControlsState {
        VirtualControlsState(
            isEnabled: true,
            layout: layout,
            axes: defaultAxes(for: layout),
            buttons: defaultButtons(for: layout),
            consumedTouchIds: []
        )
    }

    private static func defaultAxes(for layout: VirtualControlsLayout) -> [VirtualAxisKind: VirtualAxisSliderState] {
        Dictionary(
            uniqueKeysWithValues: layout.axisSliderLayouts.map { axisLayout in
                let neutralValue = axisLayout.neutralValue
                return (
                    axisLayout.kind,
                    VirtualAxisSliderState(
                        kind: axisLayout.kind,
                        value: neutralValue,
                        thumbCenter: axisLayout.thumbCenter(for: neutralValue),
                        isActive: false
                    )
                )
            }
        )
    }

    private static func defaultButtons(for layout: VirtualControlsLayout) -> [VirtualControlButtonKind: VirtualControlButtonState] {
        Dictionary(
            uniqueKeysWithValues: layout.buttonLayouts.map { buttonLayout in
                (
                    buttonLayout.kind,
                    VirtualControlButtonState(kind: buttonLayout.kind)
                )
            }
        )
    }
}
