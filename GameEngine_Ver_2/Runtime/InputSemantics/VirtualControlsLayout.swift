import CoreGraphics
import Foundation

enum VirtualControlsHandedness: String {
    case leftMovementRightActions
    case rightMovementLeftActions
}

enum VirtualAxisKind: String, CaseIterable, Hashable {
    case steering
    case throttle
    case brake

    var neutralValue: CGFloat {
        0
    }

    var valueRange: ClosedRange<CGFloat> {
        switch self {
        case .steering:
            return -1...1
        case .throttle, .brake:
            return 0...1
        }
    }
}

enum VirtualAxisOrientation: String, Equatable {
    case horizontal
    case vertical
}

struct VirtualAxisSliderLayout: Equatable {
    var kind: VirtualAxisKind
    var orientation: VirtualAxisOrientation
    var slotFrame: CGRect
    var activationFrame: CGRect
    var thumbRadius: CGFloat
    var neutralValue: CGFloat
    var valueRange: ClosedRange<CGFloat>

    func clampedValue(_ value: CGFloat) -> CGFloat {
        Swift.max(valueRange.lowerBound, Swift.min(value, valueRange.upperBound))
    }

    func value(for location: CGPoint) -> CGFloat {
        let progress: CGFloat
        switch orientation {
        case .horizontal:
            let width = max(slotFrame.width, 0.001)
            progress = (location.x - slotFrame.minX) / width
        case .vertical:
            let height = max(slotFrame.height, 0.001)
            progress = (slotFrame.maxY - location.y) / height
        }

        let clampedProgress = Swift.max(0, Swift.min(progress, 1))
        let resolvedValue = valueRange.lowerBound + clampedProgress * (valueRange.upperBound - valueRange.lowerBound)
        return clampedValue(resolvedValue)
    }

    func thumbCenter(for value: CGFloat) -> CGPoint {
        let clampedValue = clampedValue(value)
        let denominator = max(valueRange.upperBound - valueRange.lowerBound, 0.001)
        let progress = (clampedValue - valueRange.lowerBound) / denominator

        switch orientation {
        case .horizontal:
            return CGPoint(
                x: slotFrame.minX + progress * slotFrame.width,
                y: slotFrame.midY
            )
        case .vertical:
            return CGPoint(
                x: slotFrame.midX,
                y: slotFrame.maxY - progress * slotFrame.height
            )
        }
    }

    func activeFillFrame(for value: CGFloat) -> CGRect? {
        let neutralCenter = thumbCenter(for: neutralValue)
        let activeCenter = thumbCenter(for: value)

        switch orientation {
        case .horizontal:
            let width = abs(activeCenter.x - neutralCenter.x)
            guard width > 0.5 else {
                return nil
            }

            return CGRect(
                x: min(neutralCenter.x, activeCenter.x),
                y: slotFrame.minY,
                width: width,
                height: slotFrame.height
            )
        case .vertical:
            let height = abs(activeCenter.y - neutralCenter.y)
            guard height > 0.5 else {
                return nil
            }

            return CGRect(
                x: slotFrame.minX,
                y: min(neutralCenter.y, activeCenter.y),
                width: slotFrame.width,
                height: height
            )
        }
    }
}

enum VirtualControlButtonKind: String, CaseIterable, Hashable {
    case primary
    case secondary

    var displayLabel: String {
        switch self {
        case .primary:
            return "A"
        case .secondary:
            return "B"
        }
    }
}

struct VirtualControlButtonLayout: Equatable {
    var kind: VirtualControlButtonKind
    var center: CGPoint
    var radius: CGFloat
    var hitRadius: CGFloat
}

struct VirtualControlsLayout: Equatable {
    var handedness: VirtualControlsHandedness
    var axisSliderLayouts: [VirtualAxisSliderLayout]
    var buttonLayouts: [VirtualControlButtonLayout]

    func axisSliderLayout(for kind: VirtualAxisKind) -> VirtualAxisSliderLayout? {
        axisSliderLayouts.first(where: { $0.kind == kind })
    }

    func buttonLayout(for kind: VirtualControlButtonKind) -> VirtualControlButtonLayout? {
        buttonLayouts.first(where: { $0.kind == kind })
    }

    static func make(
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        viewportID: ViewportID = .main,
        handedness: VirtualControlsHandedness = .leftMovementRightActions
    ) -> VirtualControlsLayout? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              presentation.resolvedDrawablePixelSize.width > 0,
              presentation.resolvedDrawablePixelSize.height > 0,
              let viewport = viewportLayout.viewport(for: viewportID) ?? viewportLayout.mainViewport,
              let viewportFrame = logicalViewportFrame(
                  for: viewport,
                  presentation: presentation
              ) else {
            return nil
        }

        let layoutBounds = effectiveLayoutBounds(
            viewportFrame: viewportFrame,
            presentation: presentation
        )
        let width = max(layoutBounds.width, 1)
        let height = max(layoutBounds.height, 1)
        let isLandscape = width >= height
        let shorterEdge = min(width, height)

        let trackThickness = clamp(
            shorterEdge * (isLandscape ? 0.065 : 0.075),
            min: 18,
            max: 28
        )
        let thumbRadius = clamp(
            trackThickness * 1.2,
            min: 20,
            max: 32
        )
        let steeringTrackWidth = clamp(
            width * (isLandscape ? 0.34 : 0.42),
            min: 120,
            max: 220
        )
        let actionTrackHeight = clamp(
            height * (isLandscape ? 0.54 : 0.48),
            min: 120,
            max: 220
        )
        let sideMargin = max(shorterEdge * 0.05, 24)
        let bottomMargin = max(shorterEdge * 0.05, 24)
        let movementOnLeft = handedness == .leftMovementRightActions
        let steeringActivationWidth = min(
            layoutBounds.width,
            max(width * 0.46, steeringTrackWidth + sideMargin * 2)
        )
        let actionActivationWidth = min(
            layoutBounds.width,
            max(width * 0.42, trackThickness * 6.5)
        )

        let steeringActivationFrame = CGRect(
            x: movementOnLeft ? layoutBounds.minX : layoutBounds.maxX - steeringActivationWidth,
            y: layoutBounds.minY,
            width: steeringActivationWidth,
            height: layoutBounds.height
        )
        let actionsActivationFrame = CGRect(
            x: movementOnLeft ? layoutBounds.maxX - actionActivationWidth : layoutBounds.minX,
            y: layoutBounds.minY,
            width: actionActivationWidth,
            height: layoutBounds.height
        )

        let steeringSlotCenter = CGPoint(
            x: steeringActivationFrame.midX,
            y: layoutBounds.maxY - bottomMargin - thumbRadius
        )
        let steeringSlotFrame = clampedFrame(
            CGRect(
                x: steeringSlotCenter.x - steeringTrackWidth * 0.5,
                y: steeringSlotCenter.y - trackThickness * 0.5,
                width: steeringTrackWidth,
                height: trackThickness
            ),
            within: steeringActivationFrame.insetBy(dx: sideMargin * 0.2, dy: thumbRadius * 0.35)
        )

        let sliderCenterSpacing = max(trackThickness * 3.1, thumbRadius * 2.5)
        let actionsCenterY = layoutBounds.maxY - bottomMargin - actionTrackHeight * 0.5
        let outerActionCenterX = movementOnLeft
            ? actionsActivationFrame.maxX - sideMargin - trackThickness * 0.5
            : actionsActivationFrame.minX + sideMargin + trackThickness * 0.5
        let innerActionCenterX = movementOnLeft
            ? outerActionCenterX - sliderCenterSpacing
            : outerActionCenterX + sliderCenterSpacing

        let throttleSlotFrame = clampedFrame(
            CGRect(
                x: outerActionCenterX - trackThickness * 0.5,
                y: actionsCenterY - actionTrackHeight * 0.5,
                width: trackThickness,
                height: actionTrackHeight
            ),
            within: actionsActivationFrame.insetBy(dx: sideMargin * 0.2, dy: thumbRadius * 0.35)
        )
        let brakeSlotFrame = clampedFrame(
            CGRect(
                x: innerActionCenterX - trackThickness * 0.5,
                y: actionsCenterY - actionTrackHeight * 0.5,
                width: trackThickness,
                height: actionTrackHeight
            ),
            within: actionsActivationFrame.insetBy(dx: sideMargin * 0.2, dy: thumbRadius * 0.35)
        )

        let actionHorizontalExpansion = max(sliderCenterSpacing * 0.45, thumbRadius * 1.6)
        let actionVerticalExpansion = max(thumbRadius * 1.25, 24)

        return VirtualControlsLayout(
            handedness: handedness,
            axisSliderLayouts: [
                VirtualAxisSliderLayout(
                    kind: .steering,
                    orientation: .horizontal,
                    slotFrame: steeringSlotFrame,
                    activationFrame: steeringActivationFrame,
                    thumbRadius: thumbRadius,
                    neutralValue: VirtualAxisKind.steering.neutralValue,
                    valueRange: VirtualAxisKind.steering.valueRange
                ),
                VirtualAxisSliderLayout(
                    kind: .throttle,
                    orientation: .vertical,
                    slotFrame: throttleSlotFrame,
                    activationFrame: expandedActivationFrame(
                        for: throttleSlotFrame,
                        within: actionsActivationFrame,
                        horizontalExpansion: actionHorizontalExpansion,
                        verticalExpansion: actionVerticalExpansion
                    ),
                    thumbRadius: thumbRadius,
                    neutralValue: VirtualAxisKind.throttle.neutralValue,
                    valueRange: VirtualAxisKind.throttle.valueRange
                ),
                VirtualAxisSliderLayout(
                    kind: .brake,
                    orientation: .vertical,
                    slotFrame: brakeSlotFrame,
                    activationFrame: expandedActivationFrame(
                        for: brakeSlotFrame,
                        within: actionsActivationFrame,
                        horizontalExpansion: actionHorizontalExpansion,
                        verticalExpansion: actionVerticalExpansion
                    ),
                    thumbRadius: thumbRadius,
                    neutralValue: VirtualAxisKind.brake.neutralValue,
                    valueRange: VirtualAxisKind.brake.valueRange
                )
            ],
            buttonLayouts: []
        )
    }

    private static func logicalViewportFrame(
        for viewport: ViewportDescriptor,
        presentation: PresentationState
    ) -> CGRect? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        guard drawableSize.width > 0,
              drawableSize.height > 0,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0 else {
            return nil
        }

        let logicalPixelsPerDrawableX = presentation.logicalSize.width / drawableSize.width
        let logicalPixelsPerDrawableY = presentation.logicalSize.height / drawableSize.height

        return CGRect(
            x: viewport.rectPxTopLeft.origin.x * logicalPixelsPerDrawableX,
            y: viewport.rectPxTopLeft.origin.y * logicalPixelsPerDrawableY,
            width: viewport.rectPxTopLeft.width * logicalPixelsPerDrawableX,
            height: viewport.rectPxTopLeft.height * logicalPixelsPerDrawableY
        )
    }

    private static func effectiveLayoutBounds(
        viewportFrame: CGRect,
        presentation: PresentationState
    ) -> CGRect {
        let safeArea = presentation.safeAreaInsets
        let safeFrame = CGRect(
            x: safeArea.left,
            y: safeArea.top,
            width: max(presentation.logicalSize.width - safeArea.left - safeArea.right, 0),
            height: max(presentation.logicalSize.height - safeArea.top - safeArea.bottom, 0)
        )
        let clippedSafeViewport = viewportFrame.intersection(safeFrame)

        if clippedSafeViewport.width > 0, clippedSafeViewport.height > 0 {
            return clippedSafeViewport
        }

        return viewportFrame
    }

    private static func clampedFrame(
        _ frame: CGRect,
        within bounds: CGRect
    ) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else {
            return frame
        }

        let width = min(frame.width, bounds.width)
        let height = min(frame.height, bounds.height)
        let originX = clamp(frame.origin.x, min: bounds.minX, max: bounds.maxX - width)
        let originY = clamp(frame.origin.y, min: bounds.minY, max: bounds.maxY - height)

        return CGRect(
            x: originX,
            y: originY,
            width: width,
            height: height
        )
    }

    private static func expandedActivationFrame(
        for slotFrame: CGRect,
        within bounds: CGRect,
        horizontalExpansion: CGFloat,
        verticalExpansion: CGFloat
    ) -> CGRect {
        clampedFrame(
            slotFrame.insetBy(dx: -horizontalExpansion, dy: -verticalExpansion),
            within: bounds
        )
    }

    private static func clamp(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
        Swift.max(minValue, Swift.min(value, maxValue))
    }
}
