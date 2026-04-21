import Foundation

enum VirtualControlsInputMode: String {
    case sliders
    case touchpad
}

extension VirtualControlsInputMode {
    init?(launchEnvironmentValue: String) {
        switch launchEnvironmentValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() {
        case "slider", "sliders":
            self = .sliders
        case "touchpad", "touch_pad", "touch-pad":
            self = .touchpad
        default:
            return nil
        }
    }
}
