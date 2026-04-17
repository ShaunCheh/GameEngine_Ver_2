import CoreGraphics
import Metal
import simd

private struct VirtualControlsCircleUniforms {
    var centerClip: SIMD2<Float>
    var radiusClip: SIMD2<Float>
    var fillColor: SIMD4<Float>
    var strokeColor: SIMD4<Float>
    var strokeInnerRadius: Float
    var padding: SIMD3<Float> = .zero
}

private struct VirtualControlsGlyphUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var color: SIMD4<Float>
    var glyphKind: UInt32
    var strokeHalfWidth: Float
    var padding: SIMD2<Float> = .zero
}

private struct VirtualControlCirclePrimitive {
    var center: CGPoint
    var radius: CGFloat
    var fillColor: SIMD4<Float>
    var strokeColor: SIMD4<Float>
    var strokeWidth: CGFloat
}

@MainActor
// Pure GPU helper for virtual-controls primitives. Enablement and composition
// stay in the renderer layer so this type only owns Metal encode details.
final class VirtualControlsMetalPipeline {
    private enum ShaderFunctionName {
        static let circleVertex = "virtualControlsCircleVertexMain"
        static let circleFragment = "virtualControlsCircleFragmentMain"
        static let glyphVertex = "virtualControlsGlyphVertexMain"
        static let glyphFragment = "virtualControlsGlyphFragmentMain"
    }

    private enum GlyphKind: UInt32 {
        case a = 0
        case b = 1
    }

    private static let quadLocalPositions: [SIMD2<Float>] = [
        SIMD2(-1, -1),
        SIMD2(1, -1),
        SIMD2(-1, 1),
        SIMD2(1, 1)
    ]

    private let device: MTLDevice
    private let circleVertexFunction: MTLFunction
    private let circleFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let circleVertexFunction = library.makeFunction(name: ShaderFunctionName.circleVertex),
              let circleFragmentFunction = library.makeFunction(name: ShaderFunctionName.circleFragment),
              let glyphVertexFunction = library.makeFunction(name: ShaderFunctionName.glyphVertex),
              let glyphFragmentFunction = library.makeFunction(name: ShaderFunctionName.glyphFragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("VirtualControlsMetalPipeline requires VirtualControls.metal and an overlay depth state to be available")
            return nil
        }

        self.device = device
        self.circleVertexFunction = circleVertexFunction
        self.circleFragmentFunction = circleFragmentFunction
        self.glyphVertexFunction = glyphVertexFunction
        self.glyphFragmentFunction = glyphFragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(
        virtualControls: VirtualControlsState,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard virtualControls.isEnabled,
              let layout = virtualControls.layout,
              presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              let viewport = fullSurfaceViewport(from: presentation),
              let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        // Keep the controls above the 3D scene without writing or testing depth.
        encoder.setDepthStencilState(overlayDepthStencilState)

        encodeCircle(
            primitive: joystickBasePrimitive(layout: layout),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeCircle(
            primitive: joystickKnobPrimitive(virtualControls: virtualControls, layout: layout),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )

        for buttonLayout in layout.buttonLayouts {
            let buttonState = virtualControls.buttonState(for: buttonLayout.kind)
            encodeCircle(
                primitive: buttonPrimitive(buttonLayout: buttonLayout, buttonState: buttonState),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
            encodeGlyph(
                kind: glyphKind(for: buttonLayout.kind),
                center: buttonLayout.center,
                size: buttonLayout.radius * 0.62,
                color: glyphColor(for: buttonState),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }

    private func encodeCircle(
        primitive: VirtualControlCirclePrimitive,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = circlePipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ),
              let uniforms = circleUniforms(for: primitive, presentation: presentation) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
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
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
    }

    private func encodeGlyph(
        kind: GlyphKind,
        center: CGPoint,
        size: CGFloat,
        color: SIMD4<Float>,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = glyphPipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ),
              let uniforms = glyphUniforms(
                  kind: kind,
                  center: center,
                  size: size,
                  color: color,
                  presentation: presentation
              ) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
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
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
    }

    private func circlePipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = circlePipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "VirtualControlsMetalPipeline.Circle.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = circleVertexFunction
        descriptor.fragmentFunction = circleFragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            circlePipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("VirtualControlsMetalPipeline failed to create circle pipeline state: \(error)")
            return nil
        }
    }

    private func glyphPipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = glyphPipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "VirtualControlsMetalPipeline.Glyph.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = glyphVertexFunction
        descriptor.fragmentFunction = glyphFragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            glyphPipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("VirtualControlsMetalPipeline failed to create glyph pipeline state: \(error)")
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
        descriptor.label = "VirtualControlsMetalPipeline.OverlayDepth"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
    }

    private func configureAlphaBlending(for attachment: MTLRenderPipelineColorAttachmentDescriptor?) {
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

    private func joystickBasePrimitive(layout: VirtualControlsLayout) -> VirtualControlCirclePrimitive {
        VirtualControlCirclePrimitive(
            center: layout.joystickBaseCenter,
            radius: layout.joystickBaseRadius,
            fillColor: rgba(0.35, 0.35, 0.35, 0.18),
            strokeColor: rgba(0.28, 0.28, 0.28, 0.42),
            strokeWidth: 2
        )
    }

    private func joystickKnobPrimitive(
        virtualControls: VirtualControlsState,
        layout: VirtualControlsLayout
    ) -> VirtualControlCirclePrimitive {
        let knobCenter = virtualControls.joystick.isActive ? virtualControls.joystick.knobPosition : layout.joystickBaseCenter
        let fillColor = virtualControls.joystick.isActive
            ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.35)
            : rgba(0.32, 0.32, 0.32, 0.26)
        let strokeColor = virtualControls.joystick.isActive
            ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.78)
            : rgba(0.26, 0.26, 0.26, 0.48)

        return VirtualControlCirclePrimitive(
            center: knobCenter,
            radius: layout.joystickKnobRadius,
            fillColor: fillColor,
            strokeColor: strokeColor,
            strokeWidth: 2
        )
    }

    private func buttonPrimitive(
        buttonLayout: VirtualControlButtonLayout,
        buttonState: VirtualControlButtonState
    ) -> VirtualControlCirclePrimitive {
        let fillColor = buttonState.isPressed
            ? rgba(1, 149.0 / 255.0, 0, 0.42)
            : rgba(0.35, 0.35, 0.35, 0.18)
        let strokeColor = buttonState.isPressed
            ? rgba(1, 149.0 / 255.0, 0, 0.88)
            : rgba(0.28, 0.28, 0.28, 0.46)

        return VirtualControlCirclePrimitive(
            center: buttonLayout.center,
            radius: buttonLayout.radius,
            fillColor: fillColor,
            strokeColor: strokeColor,
            strokeWidth: 2
        )
    }

    private func glyphColor(for buttonState: VirtualControlButtonState) -> SIMD4<Float> {
        buttonState.isPressed
            ? rgba(1, 1, 1, 0.96)
            : rgba(0.25, 0.25, 0.25, 0.82)
    }

    private func glyphKind(for buttonKind: VirtualControlButtonKind) -> GlyphKind {
        switch buttonKind {
        case .primary:
            return .a
        case .secondary:
            return .b
        }
    }

    private func circleUniforms(
        for primitive: VirtualControlCirclePrimitive,
        presentation: PresentationState
    ) -> VirtualControlsCircleUniforms? {
        guard let centerClip = clipPoint(for: primitive.center, presentation: presentation),
              let radiusClip = clipRadius(for: primitive.radius, presentation: presentation),
              primitive.radius > 0 else {
            return nil
        }

        let strokeRatio = max(0, min(1, Float((primitive.radius - primitive.strokeWidth) / primitive.radius)))
        return VirtualControlsCircleUniforms(
            centerClip: centerClip,
            radiusClip: radiusClip,
            fillColor: primitive.fillColor,
            strokeColor: primitive.strokeColor,
            strokeInnerRadius: strokeRatio
        )
    }

    private func glyphUniforms(
        kind: GlyphKind,
        center: CGPoint,
        size: CGFloat,
        color: SIMD4<Float>,
        presentation: PresentationState
    ) -> VirtualControlsGlyphUniforms? {
        guard size > 0,
              let centerClip = clipPoint(for: center, presentation: presentation),
              let halfSizeClip = clipHalfExtent(for: size / 2, presentation: presentation) else {
            return nil
        }

        return VirtualControlsGlyphUniforms(
            centerClip: centerClip,
            halfSizeClip: halfSizeClip,
            color: color,
            glyphKind: kind.rawValue,
            strokeHalfWidth: 0.16
        )
    }

    private func clipPoint(
        for logicalPoint: CGPoint,
        presentation: PresentationState
    ) -> SIMD2<Float>? {
        guard presentation.logicalSize.width > 0, presentation.logicalSize.height > 0 else {
            return nil
        }

        let x = Float((logicalPoint.x / presentation.logicalSize.width) * 2 - 1)
        let y = Float(1 - (logicalPoint.y / presentation.logicalSize.height) * 2)
        return SIMD2(x, y)
    }

    private func clipRadius(
        for logicalRadius: CGFloat,
        presentation: PresentationState
    ) -> SIMD2<Float>? {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              logicalRadius > 0 else {
            return nil
        }

        return SIMD2(
            Float((logicalRadius / presentation.logicalSize.width) * 2),
            Float((logicalRadius / presentation.logicalSize.height) * 2)
        )
    }

    private func clipHalfExtent(
        for logicalHalfExtent: CGFloat,
        presentation: PresentationState
    ) -> SIMD2<Float>? {
        clipRadius(for: logicalHalfExtent, presentation: presentation)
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

    private func fullSurfaceScissorRect(from presentation: PresentationState) -> MTLScissorRect? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        let width = Int(max(drawableSize.width.rounded(.down), 0))
        let height = Int(max(drawableSize.height.rounded(.down), 0))
        guard width > 0, height > 0 else {
            return nil
        }

        return MTLScissorRect(x: 0, y: 0, width: width, height: height)
    }

    private func rgba(_ red: Float, _ green: Float, _ blue: Float, _ alpha: Float) -> SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}
