import CoreGraphics
import Foundation
import Metal
import simd

private struct DrivingInputHUDSectorUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var halfSizePoints: SIMD2<Float>
    var padding0: SIMD2<Float> = .zero
    var fillColor: SIMD4<Float>
    var innerRadiusPoints: Float
    var outerRadiusPoints: Float
    var startAngleRadians: Float
    var endAngleRadians: Float
}

private struct DrivingInputHUDTriangleVertex {
    var positionClip: SIMD2<Float>
}

private struct DrivingInputHUDTriangleColor {
    var fillColor: SIMD4<Float>
}

@MainActor
final class DrivingInputHUDMetalPipeline {
    private enum ShaderFunctionName {
        static let sectorVertex = "drivingInputHUDSectorVertexMain"
        static let sectorFragment = "drivingInputHUDSectorFragmentMain"
        static let triangleVertex = "drivingInputHUDTriangleVertexMain"
        static let triangleFragment = "drivingInputHUDTriangleFragmentMain"
    }

    private static let quadLocalPositions: [SIMD2<Float>] = [
        SIMD2(-1, -1),
        SIMD2(1, -1),
        SIMD2(-1, 1),
        SIMD2(1, 1)
    ]

    private static let semantics = DrivingInputHUDSemantics.racingDefault

    private let device: MTLDevice
    private let sectorVertexFunction: MTLFunction
    private let sectorFragmentFunction: MTLFunction
    private let triangleVertexFunction: MTLFunction
    private let triangleFragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var sectorPipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var trianglePipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let sectorVertexFunction = library.makeFunction(name: ShaderFunctionName.sectorVertex),
              let sectorFragmentFunction = library.makeFunction(name: ShaderFunctionName.sectorFragment),
              let triangleVertexFunction = library.makeFunction(name: ShaderFunctionName.triangleVertex),
              let triangleFragmentFunction = library.makeFunction(name: ShaderFunctionName.triangleFragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("DrivingInputHUDMetalPipeline requires DrivingInputHUD.metal and an overlay depth state")
            return nil
        }

        self.device = device
        self.sectorVertexFunction = sectorVertexFunction
        self.sectorFragmentFunction = sectorFragmentFunction
        self.triangleVertexFunction = triangleVertexFunction
        self.triangleFragmentFunction = triangleFragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(
        drivingInputHUD: RenderDrivingInputHUDSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let layout = DrivingInputHUDLayoutResolver.resolve(
            drivingInputHUD: drivingInputHUD,
            presentation: presentation,
            viewportLayout: viewportLayout
        ),
        let viewport = fullSurfaceViewport(from: presentation),
        let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        encoder.setDepthStencilState(overlayDepthStencilState)

        encodeThrottleBackgroundSector(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeThrottleFillSector(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeSteeringArc(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeSteeringTriangle(
            layout: layout,
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeThrottleBackgroundSector(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard layout.showsThrottleBackgroundSector,
              let uniforms = sectorUniforms(
                  center: layout.arcCenter,
                  innerRadius: layout.throttleBackgroundInnerRadius,
                  outerRadius: layout.throttleBackgroundOuterRadius,
                  startAngleRadians: layout.throttleSectorStartAngleRadians,
                  endAngleRadians: layout.throttleSectorEndAngleRadians,
                  fillColor: rgba(
                      1.0,
                      0.72,
                      0.24,
                      Float(Self.semantics.throttleSector.backgroundAlpha)
                  ),
                  presentation: presentation
              ) else {
            return
        }

        encodeSector(
            uniforms: uniforms,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeThrottleFillSector(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard layout.showsThrottleFillSector,
              let uniforms = sectorUniforms(
            center: layout.arcCenter,
            innerRadius: layout.throttleFilledInnerRadius,
            outerRadius: layout.throttleFilledOuterRadius,
            startAngleRadians: layout.throttleFilledStartAngleRadians,
            endAngleRadians: layout.throttleFilledEndAngleRadians,
            fillColor: rgba(
                1.0,
                0.72,
                0.24,
                Float(Self.semantics.throttleSector.foregroundAlpha)
            ),
            presentation: presentation
        ) else {
            return
        }

        encodeSector(
            uniforms: uniforms,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeSteeringArc(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        let bandHalfThickness = layout.arcThickness * 0.5
        guard let uniforms = sectorUniforms(
            center: layout.arcCenter,
            innerRadius: layout.arcRadius - bandHalfThickness,
            outerRadius: layout.arcRadius + bandHalfThickness,
            startAngleRadians: layout.arcStartAngleRadians,
            endAngleRadians: layout.arcEndAngleRadians,
            fillColor: rgba(0.95, 0.97, 1.0, 0.26),
            presentation: presentation
        ) else {
            return
        }

        encodeSector(
            uniforms: uniforms,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    private func encodeSteeringTriangle(
        layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = trianglePipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ),
        let vertices = triangleVertices(
            for: layout,
            presentation: presentation
        ) else {
            return
        }

        var triangleColor = DrivingInputHUDTriangleColor(
            fillColor: rgba(0.90, 0.18, 0.16, 0.98)
        )

        encoder.setRenderPipelineState(pipelineState)
        vertices.withUnsafeBufferPointer { vertexBuffer in
            guard let baseAddress = vertexBuffer.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: vertexBuffer.count * MemoryLayout<DrivingInputHUDTriangleVertex>.stride,
                index: 0
            )
        }
        withUnsafeBytes(of: &triangleColor) { colorBytes in
            guard let baseAddress = colorBytes.baseAddress else {
                return
            }

            encoder.setFragmentBytes(
                baseAddress,
                length: colorBytes.count,
                index: 0
            )
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
    }

    private func encodeSector(
        uniforms: DrivingInputHUDSectorUniforms,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = sectorPipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        setQuadVertices(on: encoder)
        setSectorUniforms(uniforms, on: encoder)
        encoder.drawPrimitives(
            type: .triangleStrip,
            vertexStart: 0,
            vertexCount: Self.quadLocalPositions.count
        )
    }

    private func sectorPipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = sectorPipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "DrivingInputHUDMetalPipeline.Sector.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = sectorVertexFunction
        descriptor.fragmentFunction = sectorFragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            sectorPipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("DrivingInputHUDMetalPipeline failed to create sector pipeline state: \(error)")
            return nil
        }
    }

    private func trianglePipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = trianglePipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "DrivingInputHUDMetalPipeline.Triangle.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = triangleVertexFunction
        descriptor.fragmentFunction = triangleFragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            trianglePipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("DrivingInputHUDMetalPipeline failed to create triangle pipeline state: \(error)")
            return nil
        }
    }

    private func cacheKey(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> UInt {
        (UInt(colorPixelFormat.rawValue) << 32) | UInt(depthStencilPixelFormat.rawValue)
    }

    private static func makeOverlayDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "DrivingInputHUDMetalPipeline.OverlayDepth"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
    }

    private func configureAlphaBlending(
        for attachment: MTLRenderPipelineColorAttachmentDescriptor?
    ) {
        guard let attachment else {
            return
        }

        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .sourceAlpha
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .sourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    }

    private func setQuadVertices(on encoder: MTLRenderCommandEncoder) {
        Self.quadLocalPositions.withUnsafeBufferPointer { vertexBuffer in
            guard let baseAddress = vertexBuffer.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: vertexBuffer.count * MemoryLayout<SIMD2<Float>>.stride,
                index: 0
            )
        }
    }

    private func setSectorUniforms(
        _ uniforms: DrivingInputHUDSectorUniforms,
        on encoder: MTLRenderCommandEncoder
    ) {
        withUnsafeBytes(of: uniforms) { uniformBytes in
            guard let baseAddress = uniformBytes.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: uniformBytes.count,
                index: 1
            )
            encoder.setFragmentBytes(
                baseAddress,
                length: uniformBytes.count,
                index: 0
            )
        }
    }

    private func sectorUniforms(
        center: CGPoint,
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        startAngleRadians: CGFloat,
        endAngleRadians: CGFloat,
        fillColor: SIMD4<Float>,
        presentation: PresentationState
    ) -> DrivingInputHUDSectorUniforms? {
        let resolvedInnerRadius = max(innerRadius, 0)
        let resolvedOuterRadius = max(outerRadius, 0)
        guard resolvedOuterRadius > resolvedInnerRadius + 0.25,
              let centerClip = clipPoint(
                  for: center,
                  presentation: presentation
              ) else {
            return nil
        }

        let paddedOuterRadius = resolvedOuterRadius + 2
        guard let halfSizeClip = clipHalfSize(
            for: CGSize(width: paddedOuterRadius, height: paddedOuterRadius),
            presentation: presentation
        ) else {
            return nil
        }

        return DrivingInputHUDSectorUniforms(
            centerClip: centerClip,
            halfSizeClip: halfSizeClip,
            halfSizePoints: SIMD2(
                Float(paddedOuterRadius),
                Float(paddedOuterRadius)
            ),
            fillColor: fillColor,
            innerRadiusPoints: Float(resolvedInnerRadius),
            outerRadiusPoints: Float(resolvedOuterRadius),
            startAngleRadians: Float(startAngleRadians),
            endAngleRadians: Float(endAngleRadians)
        )
    }

    private func triangleVertices(
        for layout: DrivingInputHUDResolvedLayout,
        presentation: PresentationState
    ) -> [DrivingInputHUDTriangleVertex]? {
        let directionToCenter = CGVector(
            dx: layout.arcCenter.x - layout.indicatorCenter.x,
            dy: layout.arcCenter.y - layout.indicatorCenter.y
        )
        let directionLength = sqrt(
            (directionToCenter.dx * directionToCenter.dx)
                + (directionToCenter.dy * directionToCenter.dy)
        )
        guard directionLength > 0.001 else {
            return nil
        }

        let normalizedDirection = CGVector(
            dx: directionToCenter.dx / directionLength,
            dy: directionToCenter.dy / directionLength
        )
        let perpendicular = CGVector(
            dx: -normalizedDirection.dy,
            dy: normalizedDirection.dx
        )

        let tip = point(
            from: layout.indicatorCenter,
            offset: normalizedDirection,
            distance: layout.indicatorSize * 0.72
        )
        let baseCenter = point(
            from: layout.indicatorCenter,
            offset: normalizedDirection,
            distance: -(layout.indicatorSize * 0.38)
        )
        let baseHalfWidth = layout.indicatorSize * 0.52
        let baseLeft = point(
            from: baseCenter,
            offset: perpendicular,
            distance: baseHalfWidth
        )
        let baseRight = point(
            from: baseCenter,
            offset: perpendicular,
            distance: -baseHalfWidth
        )

        guard let tipClip = clipPoint(for: tip, presentation: presentation),
              let baseLeftClip = clipPoint(for: baseLeft, presentation: presentation),
              let baseRightClip = clipPoint(for: baseRight, presentation: presentation) else {
            return nil
        }

        return [
            DrivingInputHUDTriangleVertex(positionClip: tipClip),
            DrivingInputHUDTriangleVertex(positionClip: baseLeftClip),
            DrivingInputHUDTriangleVertex(positionClip: baseRightClip)
        ]
    }

    private func point(
        from origin: CGPoint,
        offset: CGVector,
        distance: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: origin.x + offset.dx * distance,
            y: origin.y + offset.dy * distance
        )
    }

    private func clipPoint(
        for logicalPoint: CGPoint,
        presentation: PresentationState
    ) -> SIMD2<Float>? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0 else {
            return nil
        }

        let x = Float((logicalPoint.x / presentation.logicalSize.width) * 2 - 1)
        let y = Float(1 - (logicalPoint.y / presentation.logicalSize.height) * 2)
        return SIMD2(x, y)
    }

    private func clipHalfSize(
        for logicalHalfSize: CGSize,
        presentation: PresentationState
    ) -> SIMD2<Float>? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              logicalHalfSize.width > 0,
              logicalHalfSize.height > 0 else {
            return nil
        }

        return SIMD2(
            Float((logicalHalfSize.width / presentation.logicalSize.width) * 2),
            Float((logicalHalfSize.height / presentation.logicalSize.height) * 2)
        )
    }

    private func fullSurfaceViewport(from presentation: PresentationState) -> MTLViewport? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        guard drawableSize.width > 0, drawableSize.height > 0 else {
            return nil
        }

        return MTLViewport(
            originX: 0,
            originY: 0,
            width: Double(drawableSize.width),
            height: Double(drawableSize.height),
            znear: 0,
            zfar: 1
        )
    }

    private func fullSurfaceScissorRect(
        from presentation: PresentationState
    ) -> MTLScissorRect? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        let width = Int(max(drawableSize.width.rounded(.down), 0))
        let height = Int(max(drawableSize.height.rounded(.down), 0))
        guard width > 0, height > 0 else {
            return nil
        }

        return MTLScissorRect(x: 0, y: 0, width: width, height: height)
    }

    private func rgba(
        _ red: Float,
        _ green: Float,
        _ blue: Float,
        _ alpha: Float
    ) -> SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}
