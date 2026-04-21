import CoreGraphics
import Foundation

struct DrivingInputHUDSharedArcGeometry: Equatable {
    var center: CGPoint
    var radius: CGFloat
    var thickness: CGFloat
    var startAngleRadians: CGFloat
    var endAngleRadians: CGFloat
    var sweepRadians: CGFloat
}

struct DrivingInputHUDSharedArcSemantics: Equatable {
    var topCenterAngleRadians: CGFloat = -.pi / 2
    var sweepRadians: CGFloat = (.pi * 2) / 3
    var steeringBandThickness: CGFloat = 12
    var preferredArcWidthLandscapeRatio: CGFloat = 0.32
    var preferredArcWidthPortraitRatio: CGFloat = 0.52
    var preferredArcWidthMin: CGFloat = 160
    var preferredArcWidthMax: CGFloat = 280
    var indicatorSizeRatio: CGFloat = 0.032
    var indicatorSizeMin: CGFloat = 12
    var indicatorSizeMax: CGFloat = 14
    var bottomMarginRatio: CGFloat = 0.04
    var bottomMarginMin: CGFloat = 14
    var bottomMarginMax: CGFloat = 18
}

enum DrivingInputHUDThrottleSectorPlacement: Equatable {
    case insideSharedArc
}

enum DrivingInputHUDThrottleFillMode: Equatable {
    case angularSweep
    case radialOutward
}

struct DrivingInputHUDThrottleSectorSemantics: Equatable {
    var placement: DrivingInputHUDThrottleSectorPlacement = .insideSharedArc
    var fillMode: DrivingInputHUDThrottleFillMode = .angularSweep
    var showsBackgroundSector: Bool = true
    var radialInsetFromSteeringArcPoints: CGFloat = 6
    var minimumSectorThicknessPoints: CGFloat = 16
    var maximumSectorThicknessRatio: CGFloat = 0.36
    var backgroundAlpha: CGFloat = 0.16
    var foregroundAlpha: CGFloat = 0.88
}

struct DrivingInputHUDSemantics: Equatable {
    var sharedArc = DrivingInputHUDSharedArcSemantics()
    var throttleSector = DrivingInputHUDThrottleSectorSemantics()

    static let racingDefault = DrivingInputHUDSemantics()
}

struct DrivingInputHUDResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var throttleInput: CGFloat
    var sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
    var throttleSectorInnerRadius: CGFloat
    var throttleSectorOuterRadius: CGFloat
    var throttleFillRatio: CGFloat
    var throttleFillMode: DrivingInputHUDThrottleFillMode
    var showsThrottleBackgroundSector: Bool

    var arcCenter: CGPoint {
        sharedArcGeometry.center
    }

    var arcRadius: CGFloat {
        sharedArcGeometry.radius
    }

    var arcThickness: CGFloat {
        sharedArcGeometry.thickness
    }

    var arcStartAngleRadians: CGFloat {
        sharedArcGeometry.startAngleRadians
    }

    var arcEndAngleRadians: CGFloat {
        sharedArcGeometry.endAngleRadians
    }

    var arcSweepRadians: CGFloat {
        sharedArcGeometry.sweepRadians
    }

    var throttleSectorStartAngleRadians: CGFloat {
        sharedArcGeometry.startAngleRadians
    }

    var throttleSectorEndAngleRadians: CGFloat {
        sharedArcGeometry.endAngleRadians
    }

    var throttleSectorSweepRadians: CGFloat {
        sharedArcGeometry.sweepRadians
    }

    var throttleBackgroundInnerRadius: CGFloat {
        throttleSectorInnerRadius
    }

    var throttleBackgroundOuterRadius: CGFloat {
        throttleSectorOuterRadius
    }

    var throttleSectorThickness: CGFloat {
        max(throttleSectorOuterRadius - throttleSectorInnerRadius, 0)
    }

    var throttleFilledInnerRadius: CGFloat {
        switch throttleFillMode {
        case .angularSweep, .radialOutward:
            throttleSectorInnerRadius
        }
    }

    var throttleFilledOuterRadius: CGFloat {
        switch throttleFillMode {
        case .angularSweep:
            throttleSectorOuterRadius
        case .radialOutward:
            throttleSectorInnerRadius + (throttleSectorThickness * throttleFillRatio)
        }
    }

    var throttleFilledStartAngleRadians: CGFloat {
        switch throttleFillMode {
        case .angularSweep, .radialOutward:
            throttleSectorStartAngleRadians
        }
    }

    var throttleFilledEndAngleRadians: CGFloat {
        switch throttleFillMode {
        case .angularSweep:
            throttleSectorStartAngleRadians + (throttleSectorSweepRadians * throttleFillRatio)
        case .radialOutward:
            throttleSectorEndAngleRadians
        }
    }

    var showsThrottleFillSector: Bool {
        throttleFillRatio > 0.001
    }
}

/// Resolves the unified driving-input HUD against the gameplay viewport instead
/// of the whole screen so steering and throttle stay aligned with the 3D scene
/// area in split-screen racing layouts.
enum DrivingInputHUDLayoutResolver {
    private static let semantics = DrivingInputHUDSemantics.racingDefault

    static func resolve(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> DrivingInputHUDResolvedLayout? {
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
        let steeringInput = clamped(CGFloat(drivingInputHUD.steeringInput), min: -1, max: 1)
        let throttleInput = clamped(CGFloat(drivingInputHUD.throttleInput), min: 0, max: 1)
        let sharedArcSemantics = Self.semantics.sharedArc
        let indicatorSize = clamped(
            shorterEdge * sharedArcSemantics.indicatorSizeRatio,
            min: sharedArcSemantics.indicatorSizeMin,
            max: sharedArcSemantics.indicatorSizeMax
        )
        guard let sharedArcGeometry = sharedArcGeometry(
            layoutBounds: layoutBounds,
            shorterEdge: shorterEdge,
            indicatorSize: indicatorSize
        ) else {
            return nil
        }

        let indicatorAngleRadians = sharedArcSemantics.topCenterAngleRadians
            + ((sharedArcGeometry.sweepRadians * 0.5) * steeringInput)
        let indicatorCenter = pointOnArc(
            center: sharedArcGeometry.center,
            radius: sharedArcGeometry.radius,
            angleRadians: indicatorAngleRadians
        )
        let throttleSectorGeometry = throttleSectorGeometry(sharedArcGeometry: sharedArcGeometry)

        return DrivingInputHUDResolvedLayout(
            viewportFrame: viewportFrame.integral,
            layoutBounds: layoutBounds.integral,
            steeringInput: steeringInput,
            throttleInput: throttleInput,
            sharedArcGeometry: sharedArcGeometry,
            indicatorAngleRadians: indicatorAngleRadians,
            indicatorCenter: indicatorCenter,
            indicatorSize: indicatorSize,
            throttleSectorInnerRadius: throttleSectorGeometry.innerRadius,
            throttleSectorOuterRadius: throttleSectorGeometry.outerRadius,
            throttleFillRatio: throttleInput,
            throttleFillMode: Self.semantics.throttleSector.fillMode,
            showsThrottleBackgroundSector: Self.semantics.throttleSector.showsBackgroundSector
        )
    }

    private static func sharedArcGeometry(
        layoutBounds: CGRect,
        shorterEdge: CGFloat,
        indicatorSize: CGFloat
    ) -> DrivingInputHUDSharedArcGeometry? {
        let sharedArcSemantics = Self.semantics.sharedArc
        let halfSweep = sharedArcSemantics.sweepRadians * 0.5
        let bottomMargin = clamped(
            shorterEdge * sharedArcSemantics.bottomMarginRatio,
            min: sharedArcSemantics.bottomMarginMin,
            max: sharedArcSemantics.bottomMarginMax
        )
        let preferredArcWidth = clamped(
            layoutBounds.width * (
                layoutBounds.width >= layoutBounds.height
                    ? sharedArcSemantics.preferredArcWidthLandscapeRatio
                    : sharedArcSemantics.preferredArcWidthPortraitRatio
            ),
            min: sharedArcSemantics.preferredArcWidthMin,
            max: sharedArcSemantics.preferredArcWidthMax
        )
        let widthConstrainedRadius = preferredArcWidth / max(2 * sin(halfSweep), 0.001)
        let heightConstrainedRadius = max(
            (layoutBounds.height - bottomMargin - (indicatorSize * 2)) * 2,
            0
        )
        let arcRadius = min(widthConstrainedRadius, heightConstrainedRadius)
        let arcThickness = sharedArcSemantics.steeringBandThickness
        guard arcRadius > max(arcThickness, indicatorSize * 3) else {
            return nil
        }

        let arcBottomY = layoutBounds.maxY - bottomMargin - (indicatorSize * 0.4)
        let arcCenter = CGPoint(
            x: layoutBounds.midX,
            y: arcBottomY + (arcRadius * 0.5)
        )

        return DrivingInputHUDSharedArcGeometry(
            center: arcCenter,
            radius: arcRadius,
            thickness: arcThickness,
            startAngleRadians: sharedArcSemantics.topCenterAngleRadians - halfSweep,
            endAngleRadians: sharedArcSemantics.topCenterAngleRadians + halfSweep,
            sweepRadians: sharedArcSemantics.sweepRadians
        )
    }

    private static func throttleSectorGeometry(
        sharedArcGeometry: DrivingInputHUDSharedArcGeometry
    ) -> (innerRadius: CGFloat, outerRadius: CGFloat) {
        let throttleSemantics = Self.semantics.throttleSector

        switch throttleSemantics.placement {
        case .insideSharedArc:
            let steeringInnerRadius = max(
                sharedArcGeometry.radius - (sharedArcGeometry.thickness * 0.5),
                0
            )
            let sectorOuterRadius = max(
                steeringInnerRadius - throttleSemantics.radialInsetFromSteeringArcPoints,
                0
            )
            let preferredSectorThickness = max(
                throttleSemantics.minimumSectorThicknessPoints,
                sharedArcGeometry.radius * throttleSemantics.maximumSectorThicknessRatio
            )
            let sectorThickness = min(preferredSectorThickness, sectorOuterRadius)
            let sectorInnerRadius = max(sectorOuterRadius - sectorThickness, 0)
            return (sectorInnerRadius, sectorOuterRadius)
        }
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
