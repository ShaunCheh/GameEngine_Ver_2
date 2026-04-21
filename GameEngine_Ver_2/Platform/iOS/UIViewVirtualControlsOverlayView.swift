#if os(iOS)
import UIKit

@MainActor
final class UIViewVirtualControlsOverlayView: UIView {
    var presentation: VirtualControlsPresentation = .hidden {
        didSet {
            let shouldHide = !presentation.isVisible
            if isHidden != shouldHide {
                isHidden = shouldHide
            }

            guard oldValue != presentation else {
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
        switch presentation {
        case .hidden:
            return
        case .sliders(let sliderPresentation):
            drawAxisSliders(presentation: sliderPresentation)
            drawButtons(presentation: sliderPresentation)
        case .touchpad(let touchpadPresentation):
            drawTouchpad(presentation: touchpadPresentation)
        }
    }

    private func drawAxisSliders(presentation sliderPresentation: SliderVirtualControlsPresentation) {
        let layout = sliderPresentation.layout
        for axisLayout in layout.axisSliderLayouts {
            let axisState = sliderPresentation.axisState(for: axisLayout.kind)
            let slotPath = UIBezierPath(
                roundedRect: axisLayout.slotFrame,
                cornerRadius: min(axisLayout.slotFrame.width, axisLayout.slotFrame.height) * 0.5
            )
            UIColor(white: 0.35, alpha: 0.18).setFill()
            slotPath.fill()
            UIColor(white: 0.28, alpha: 0.42).setStroke()
            slotPath.lineWidth = 2
            slotPath.stroke()

            if let fillFrame = axisLayout.activeFillFrame(for: axisState.value) {
                let fillPath = UIBezierPath(
                    roundedRect: fillFrame,
                    cornerRadius: min(fillFrame.width, fillFrame.height) * 0.5
                )
                axisAccentColor(for: axisLayout.kind).withAlphaComponent(0.34).setFill()
                fillPath.fill()
            }

            let knobCenter = axisState.thumbCenter == .zero
                ? axisLayout.thumbCenter(for: axisLayout.neutralValue)
                : axisState.thumbCenter
            let knobRect = CGRect(
                x: knobCenter.x - axisLayout.thumbRadius,
                y: knobCenter.y - axisLayout.thumbRadius,
                width: axisLayout.thumbRadius * 2,
                height: axisLayout.thumbRadius * 2
            )
            let knobPath = UIBezierPath(ovalIn: knobRect)
            let accentColor = axisAccentColor(for: axisLayout.kind)
            let knobFillColor = axisState.isActive
                ? accentColor.withAlphaComponent(0.35)
                : UIColor(white: 0.32, alpha: 0.26)
            let knobStrokeColor = axisState.isActive
                ? accentColor.withAlphaComponent(0.82)
                : UIColor(white: 0.26, alpha: 0.48)

            knobFillColor.setFill()
            knobPath.fill()
            knobStrokeColor.setStroke()
            knobPath.lineWidth = 2
            knobPath.stroke()
        }
    }

    private func drawButtons(presentation sliderPresentation: SliderVirtualControlsPresentation) {
        let layout = sliderPresentation.layout
        for buttonLayout in layout.buttonLayouts {
            let buttonState = sliderPresentation.buttonState(for: buttonLayout.kind)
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

    private func drawTouchpad(presentation touchpadPresentation: TouchpadVirtualControlsPresentation) {
        guard touchpadPresentation.isVisible else {
            return
        }

        let activity = touchpadPresentation.activityMagnitude
        let padPath = UIBezierPath(
            roundedRect: touchpadPresentation.padFrame,
            cornerRadius: touchpadCornerRadius(for: touchpadPresentation)
        )
        let accentColor = UIColor.systemCyan
        let fillColor = touchpadPresentation.isActive
            ? accentColor.withAlphaComponent(0.10 + activity * 0.08)
            : UIColor(white: 0.22, alpha: 0.10)
        let strokeColor = touchpadPresentation.isActive
            ? accentColor.withAlphaComponent(0.48 + activity * 0.24)
            : UIColor(white: 0.30, alpha: 0.42)

        fillColor.setFill()
        padPath.fill()
        strokeColor.setStroke()
        padPath.lineWidth = 2
        padPath.stroke()

        guard touchpadPresentation.isActive else {
            return
        }

        let indicatorRadius = touchpadIndicatorRadius(for: touchpadPresentation)
        if let anchorPoint = touchpadPresentation.clampedAnchorPoint(inset: indicatorRadius + 6) {
            drawTouchpadMarker(
                center: anchorPoint,
                radius: max(indicatorRadius * 0.72, 12),
                fillColor: UIColor.white.withAlphaComponent(0.04),
                strokeColor: UIColor.white.withAlphaComponent(0.30)
            )
        }

        if let currentPoint = touchpadPresentation.clampedCurrentPoint(inset: indicatorRadius + 6) {
            drawTouchpadMarker(
                center: currentPoint,
                radius: indicatorRadius,
                fillColor: accentColor.withAlphaComponent(0.22 + activity * 0.20),
                strokeColor: accentColor.withAlphaComponent(0.72 + activity * 0.18)
            )
        }
    }

    private func drawTouchpadMarker(
        center: CGPoint,
        radius: CGFloat,
        fillColor: UIColor,
        strokeColor: UIColor
    ) {
        let markerRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let markerPath = UIBezierPath(ovalIn: markerRect)
        fillColor.setFill()
        markerPath.fill()
        strokeColor.setStroke()
        markerPath.lineWidth = 2
        markerPath.stroke()
    }

    private func touchpadCornerRadius(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> CGFloat {
        let minDimension = min(touchpadPresentation.padFrame.width, touchpadPresentation.padFrame.height)
        return min(max(minDimension * 0.08, 18), 32)
    }

    private func touchpadIndicatorRadius(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> CGFloat {
        let minDimension = min(touchpadPresentation.padFrame.width, touchpadPresentation.padFrame.height)
        return min(max(minDimension * 0.07, 18), 26)
    }

    private func axisAccentColor(for kind: VirtualAxisKind) -> UIColor {
        switch kind {
        case .steering:
            return .systemCyan
        case .throttle:
            return .systemGreen
        case .brake:
            return .systemOrange
        }
    }
}
#endif
