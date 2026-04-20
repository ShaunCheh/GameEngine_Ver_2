import CoreGraphics
import Foundation

struct SteeringIndicatorResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var arcCenter: CGPoint
    var arcRadius: CGFloat
    var arcThickness: CGFloat
    var arcStartAngleRadians: CGFloat
    var arcEndAngleRadians: CGFloat
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
}

/// Resolves the steering indicator against the gameplay viewport instead of the
/// whole screen so the future overlay renderer can stay aligned with the 3D
/// scene area in split-screen racing layouts.
enum SteeringIndicatorLayoutResolver {
    private static let topCenterAngleRadians: CGFloat = -.pi / 2
    private static let arcSweepRadians: CGFloat = (.pi * 2) / 3

    static func resolve(
        indicator: RenderSteeringIndicatorSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> SteeringIndicatorResolvedLayout? {
        guard let viewport = ViewportLayoutGeometry.resolvedViewport(
            for: .gameplay,
            in: viewportLayout
        ),
        let viewportFrame = ViewportLayoutGeometry.logicalViewportFrame(
            for: viewport,
            presentation: presentation
        ) else {
            return nil
        }

        let layoutBounds = ViewportLayoutGeometry.effectiveLayoutBounds(
            viewportFrame: viewportFrame,
            presentation: presentation
        )
        guard layoutBounds.width > 0, layoutBounds.height > 0 else {
            return nil
        }

        let shorterEdge = min(layoutBounds.width, layoutBounds.height)
        let steeringInput = clamped(CGFloat(indicator.steeringInput), min: -1, max: 1)
        let arcThickness: CGFloat = 12
        let indicatorSize = clamped(shorterEdge * 0.032, min: 12, max: 14)
        let bottomMargin = clamped(shorterEdge * 0.04, min: 14, max: 18)
        let halfSweep = Self.arcSweepRadians * 0.5
        let preferredArcWidth = clamped(
            layoutBounds.width * (layoutBounds.width >= layoutBounds.height ? 0.32 : 0.52),
            min: 160,
            max: 280
        )
        let widthConstrainedRadius = preferredArcWidth / max(2 * sin(halfSweep), 0.001)
        let heightConstrainedRadius = max(
            (layoutBounds.height - bottomMargin - (indicatorSize * 2)) * 2,
            0
        )
        let arcRadius = min(widthConstrainedRadius, heightConstrainedRadius)
        guard arcRadius > max(arcThickness, indicatorSize * 3) else {
            return nil
        }

        let arcBottomY = layoutBounds.maxY - bottomMargin - (indicatorSize * 0.4)
        let arcCenter = CGPoint(
            x: layoutBounds.midX,
            y: arcBottomY + (arcRadius * 0.5)
        )
        let arcStartAngleRadians = Self.topCenterAngleRadians - halfSweep
        let arcEndAngleRadians = Self.topCenterAngleRadians + halfSweep
        let indicatorAngleRadians = Self.topCenterAngleRadians + (halfSweep * steeringInput)
        let indicatorCenter = pointOnArc(
            center: arcCenter,
            radius: arcRadius,
            angleRadians: indicatorAngleRadians
        )

        return SteeringIndicatorResolvedLayout(
            viewportFrame: viewportFrame.integral,
            layoutBounds: layoutBounds.integral,
            steeringInput: steeringInput,
            arcCenter: arcCenter,
            arcRadius: arcRadius,
            arcThickness: arcThickness,
            arcStartAngleRadians: arcStartAngleRadians,
            arcEndAngleRadians: arcEndAngleRadians,
            indicatorAngleRadians: indicatorAngleRadians,
            indicatorCenter: indicatorCenter,
            indicatorSize: indicatorSize
        )
    }

    private static func pointOnArc(
        center: CGPoint,
        radius: CGFloat,
        angleRadians: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: center.x + cos(angleRadians) * radius,
            y: center.y + sin(angleRadians) * radius
        )
    }

    private static func clamped(
        _ value: CGFloat,
        min minimum: CGFloat,
        max maximum: CGFloat
    ) -> CGFloat {
        Swift.min(Swift.max(value, minimum), maximum)
    }
}
