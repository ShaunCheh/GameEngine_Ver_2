import CoreGraphics
import Foundation

struct VirtualAxisState: Equatable {
    var kind: VirtualAxisKind
    var value: CGFloat = 0
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false

    init(
        kind: VirtualAxisKind,
        value: CGFloat = 0,
        isActive: Bool = false,
        pressedThisFrame: Bool = false,
        releasedThisFrame: Bool = false
    ) {
        self.kind = kind
        self.value = value
        self.isActive = isActive
        self.pressedThisFrame = pressedThisFrame
        self.releasedThisFrame = releasedThisFrame
    }
}

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var mode: VirtualControlsInputMode = .sliders
    var axes: [VirtualAxisKind: VirtualAxisState] = [:]
    var consumedTouchIds: Set<Int> = []

    var isAnyControlActive: Bool {
        axes.values.contains(where: { $0.isActive })
    }

    func axisState(for kind: VirtualAxisKind) -> VirtualAxisState {
        guard let axisState = axes[kind] else {
            return VirtualAxisState(kind: kind, value: kind.neutralValue)
        }
        return axisState
    }

    func axisValue(for kind: VirtualAxisKind) -> CGFloat {
        axisState(for: kind).value
    }

    static let disabled = VirtualControlsState()

    static func idle(mode: VirtualControlsInputMode) -> VirtualControlsState {
        VirtualControlsState(
            isEnabled: true,
            mode: mode,
            axes: defaultAxes(),
            consumedTouchIds: []
        )
    }

    private static func defaultAxes() -> [VirtualAxisKind: VirtualAxisState] {
        Dictionary(
            uniqueKeysWithValues: VirtualAxisKind.allCases.map { kind in
                (
                    kind,
                    VirtualAxisState(
                        kind: kind,
                        value: kind.neutralValue,
                        isActive: false
                    )
                )
            }
        )
    }
}
