import Foundation

struct VirtualControlsFrameResult {
    var state: VirtualControlsState
    var presentation: VirtualControlsPresentation
}

@MainActor
protocol VirtualControlsInputDriver: AnyObject {
    var mode: VirtualControlsInputMode { get }

    func processFrame(
        inputFrame: InputFrame,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        configuration: VirtualControlsSystem.Configuration
    ) -> VirtualControlsFrameResult?

    func reset()
}
