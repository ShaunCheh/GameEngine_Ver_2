#if os(iOS)
@MainActor
final class UIViewVirtualControlsRenderer: RuntimeFrameRenderer {
    private weak var overlayView: UIViewVirtualControlsOverlayView?

    init(overlayView: UIViewVirtualControlsOverlayView) {
        self.overlayView = overlayView
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let overlayView else {
            return
        }

        if context.presentation?.isVisible == true {
            overlayView.state = context.virtualControls ?? .disabled
        } else {
            overlayView.state = .disabled
        }
    }
}
#endif
