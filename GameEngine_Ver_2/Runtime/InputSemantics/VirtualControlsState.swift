import CoreGraphics
import Foundation

struct VirtualJoystickState: Equatable {
    var touchID: Int?
    var knobPosition: CGPoint = .zero
    var displacement: CGVector = .zero
    var normalizedVector: CGVector = .zero
    var magnitude: CGFloat = 0
    var isActive = false

    static let inactive = VirtualJoystickState()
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
    var joystick: VirtualJoystickState = .inactive
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = defaultButtons()
    var consumedTouchIds: Set<Int> = []

    var isAnyControlActive: Bool {
        joystick.isActive || buttons.values.contains(where: { $0.isPressed })
    }

    func buttonState(for kind: VirtualControlButtonKind) -> VirtualControlButtonState {
        buttons[kind] ?? VirtualControlButtonState(kind: kind)
    }

    static let disabled = VirtualControlsState()

    static func idle(layout: VirtualControlsLayout) -> VirtualControlsState {
        VirtualControlsState(
            isEnabled: true,
            layout: layout,
            joystick: VirtualJoystickState(
                touchID: nil,
                knobPosition: layout.joystickBaseCenter,
                displacement: .zero,
                normalizedVector: .zero,
                magnitude: 0,
                isActive: false
            ),
            buttons: defaultButtons(),
            consumedTouchIds: []
        )
    }

    private static func defaultButtons() -> [VirtualControlButtonKind: VirtualControlButtonState] {
        Dictionary(
            uniqueKeysWithValues: VirtualControlButtonKind.allCases.map { kind in
                (kind, VirtualControlButtonState(kind: kind))
            }
        )
    }
}
