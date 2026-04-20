import Foundation

private struct RacingControlAxes {
    var steering: Float = 0
    var throttle: Float = 0
    var brake: Float = 0
}

private enum RacingKeyboardKey {
    static let a: KeyCode = 0
    static let s: KeyCode = 1
    static let d: KeyCode = 2
    static let w: KeyCode = 13
    static let space: KeyCode = 49
    static let leftArrow: KeyCode = 123
    static let rightArrow: KeyCode = 124
    static let downArrow: KeyCode = 125
    static let upArrow: KeyCode = 126
}

/// Bridges the current input contracts into stable car-control fields on
/// `PlayerCarState`. Stage 3 upgrades the virtual-controls side from a
/// joystick/button model to named analog sliders without forcing downstream
/// vehicle systems to learn platform-specific touch semantics.
struct VehicleInputMappingSystem: RacingWorldSystem {
    func update(world: inout RaceWorld, context: RacingSystemContext) {
        guard world.session.phase != .finished else {
            world.playerCar.steeringInput = 0
            world.playerCar.throttleInput = 0
            world.playerCar.brakeInput = 0
            return
        }

        let keyboardAxes = controlAxes(from: context.input)
        let virtualAxes = controlAxes(from: context.virtualControls)

        let virtualSteeringState = context.virtualControls.axisState(for: .steering)
        let steering = virtualSteeringState.isActive
            ? virtualAxes.steering
            : keyboardAxes.steering
        let throttle = max(keyboardAxes.throttle, virtualAxes.throttle)
        let brake = max(keyboardAxes.brake, virtualAxes.brake)

        world.playerCar.steeringInput = clamped(steering, min: -1, max: 1)
        world.playerCar.throttleInput = clamped(throttle, min: 0, max: 1)
        world.playerCar.brakeInput = clamped(brake, min: 0, max: 1)
    }

    private func controlAxes(from input: InputFrame) -> RacingControlAxes {
        let steeringLeft = isPressedAny(
            [RacingKeyboardKey.a, RacingKeyboardKey.leftArrow],
            in: input
        )
        let steeringRight = isPressedAny(
            [RacingKeyboardKey.d, RacingKeyboardKey.rightArrow],
            in: input
        )
        let throttlePressed = isPressedAny(
            [RacingKeyboardKey.w, RacingKeyboardKey.upArrow],
            in: input
        )
        let brakePressed = isPressedAny(
            [RacingKeyboardKey.s, RacingKeyboardKey.downArrow, RacingKeyboardKey.space],
            in: input
        )

        return RacingControlAxes(
            steering: (steeringRight ? 1 : 0) - (steeringLeft ? 1 : 0),
            throttle: throttlePressed ? 1 : 0,
            brake: brakePressed ? 1 : 0
        )
    }

    private func controlAxes(from virtualControls: VirtualControlsState) -> RacingControlAxes {
        guard virtualControls.isEnabled else {
            return RacingControlAxes()
        }

        return RacingControlAxes(
            steering: Float(virtualControls.axisValue(for: .steering)),
            throttle: Float(virtualControls.axisValue(for: .throttle)),
            brake: Float(virtualControls.axisValue(for: .brake))
        )
    }

    private func isPressedAny(_ keys: [KeyCode], in input: InputFrame) -> Bool {
        keys.contains { input.keyboard.isPressed($0) }
    }
}

private func clamped(_ value: Float, min minimum: Float, max maximum: Float) -> Float {
    Swift.min(Swift.max(value, minimum), maximum)
}
