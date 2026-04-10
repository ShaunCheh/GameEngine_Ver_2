#if os(iOS)
import UIKit

@MainActor
final class VirtualControlsOverlayView: UIView {
    var state: VirtualControlsState = .disabled {
        didSet {
            let shouldHide = !state.isEnabled || state.layout == nil
            if isHidden != shouldHide {
                isHidden = shouldHide
            }

            guard oldValue != state else {
                return
            }

            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isHidden = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let layout = state.layout else {
            return
        }

        drawJoystick(layout: layout)
        drawButtons(layout: layout)
    }

    private func drawJoystick(layout: VirtualControlsLayout) {
        let baseRect = CGRect(
            x: layout.joystickBaseCenter.x - layout.joystickBaseRadius,
            y: layout.joystickBaseCenter.y - layout.joystickBaseRadius,
            width: layout.joystickBaseRadius * 2,
            height: layout.joystickBaseRadius * 2
        )

        let inactiveFillColor = UIColor(white: 0.35, alpha: 0.18)
        let inactiveStrokeColor = UIColor(white: 0.28, alpha: 0.42)
        let baseFillColor = inactiveFillColor
        let baseStrokeColor = inactiveStrokeColor
        let basePath = UIBezierPath(ovalIn: baseRect)
        baseFillColor.setFill()
        basePath.fill()
        baseStrokeColor.setStroke()
        basePath.lineWidth = 2
        basePath.stroke()

        let knobCenter = state.joystick.isActive ? state.joystick.knobPosition : layout.joystickBaseCenter
        let knobRect = CGRect(
            x: knobCenter.x - layout.joystickKnobRadius,
            y: knobCenter.y - layout.joystickKnobRadius,
            width: layout.joystickKnobRadius * 2,
            height: layout.joystickKnobRadius * 2
        )

        let knobFillColor = state.joystick.isActive
            ? UIColor.systemCyan.withAlphaComponent(0.35)
            : UIColor(white: 0.32, alpha: 0.26)
        let knobStrokeColor = state.joystick.isActive
            ? UIColor.systemCyan.withAlphaComponent(0.78)
            : UIColor(white: 0.26, alpha: 0.48)
        let knobPath = UIBezierPath(ovalIn: knobRect)
        knobFillColor.setFill()
        knobPath.fill()
        knobStrokeColor.setStroke()
        knobPath.lineWidth = 2
        knobPath.stroke()
    }

    private func drawButtons(layout: VirtualControlsLayout) {
        for buttonLayout in layout.buttonLayouts {
            let buttonState = state.buttonState(for: buttonLayout.kind)
            let rect = CGRect(
                x: buttonLayout.center.x - buttonLayout.radius,
                y: buttonLayout.center.y - buttonLayout.radius,
                width: buttonLayout.radius * 2,
                height: buttonLayout.radius * 2
            )
            let path = UIBezierPath(ovalIn: rect)
            let fillColor = buttonState.isPressed
                ? UIColor.systemOrange.withAlphaComponent(0.42)
                : UIColor(white: 0.35, alpha: 0.18)
            let strokeColor = buttonState.isPressed
                ? UIColor.systemOrange.withAlphaComponent(0.88)
                : UIColor(white: 0.28, alpha: 0.46)

            fillColor.setFill()
            path.fill()
            strokeColor.setStroke()
            path.lineWidth = 2
            path.stroke()

            let label = buttonLayout.kind.displayLabel as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: buttonLayout.radius * 0.62, weight: .semibold),
                .foregroundColor: buttonState.isPressed
                    ? UIColor.white.withAlphaComponent(0.96)
                    : UIColor(white: 0.25, alpha: 0.82)
            ]
            let labelSize = label.size(withAttributes: attributes)
            let labelRect = CGRect(
                x: buttonLayout.center.x - labelSize.width / 2,
                y: buttonLayout.center.y - labelSize.height / 2,
                width: labelSize.width,
                height: labelSize.height
            )
            label.draw(in: labelRect, withAttributes: attributes)
        }
    }
}

@MainActor
final class VirtualControlsRenderer: RuntimeFrameRenderer {
    private weak var overlayView: VirtualControlsOverlayView?

    init(overlayView: VirtualControlsOverlayView) {
        self.overlayView = overlayView
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let overlayView else {
            return
        }

        if context.renderSurface?.isVisible == true {
            overlayView.state = context.virtualControls ?? .disabled
        } else {
            overlayView.state = .disabled
        }
    }
}
#endif
