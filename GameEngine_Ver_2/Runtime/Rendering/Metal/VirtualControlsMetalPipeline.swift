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

private struct VirtualControlsRoundedRectUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var halfSizePoints: SIMD2<Float>
    var fillColor: SIMD4<Float>
    var strokeColor: SIMD4<Float>
    var cornerRadiusPoints: Float
    var strokeWidthPoints: Float
    var padding: SIMD2<Float> = .zero
}

private struct VirtualControlCirclePrimitive {
    var center: CGPoint
    var radius: CGFloat
    var fillColor: SIMD4<Float>
    var strokeColor: SIMD4<Float>
    var strokeWidth: CGFloat
}

private struct VirtualControlRoundedRectPrimitive {
    var frame: CGRect
    var cornerRadius: CGFloat
    var fillColor: SIMD4<Float>
    var strokeColor: SIMD4<Float> = .zero
    var strokeWidth: CGFloat = 0
}

@MainActor
// Pure GPU helper for virtual-controls primitives. Enablement and composition
// stay in the renderer layer so this type only owns Metal encode details.
final class VirtualControlsMetalPipeline {
    private enum ShaderFunctionName {
        static let circleVertex = "virtualControlsCircleVertexMain"
        static let circleFragment = "virtualControlsCircleFragmentMain"
        static let roundedRectVertex = "virtualControlsRoundedRectVertexMain"
        static let roundedRectFragment = "virtualControlsRoundedRectFragmentMain"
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
    private let roundedRectVertexFunction: MTLFunction
    private let roundedRectFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var roundedRectPipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let circleVertexFunction = library.makeFunction(name: ShaderFunctionName.circleVertex),
              let circleFragmentFunction = library.makeFunction(name: ShaderFunctionName.circleFragment),
              let roundedRectVertexFunction = library.makeFunction(name: ShaderFunctionName.roundedRectVertex),
              let roundedRectFragmentFunction = library.makeFunction(name: ShaderFunctionName.roundedRectFragment),
              let glyphVertexFunction = library.makeFunction(name: ShaderFunctionName.glyphVertex),
              let glyphFragmentFunction = library.makeFunction(name: ShaderFunctionName.glyphFragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("VirtualControlsMetalPipeline requires VirtualControls.metal and an overlay depth state to be available")
            return nil
        }

        self.device = device
        self.circleVertexFunction = circleVertexFunction
        self.circleFragmentFunction = circleFragmentFunction
        self.roundedRectVertexFunction = roundedRectVertexFunction
        self.roundedRectFragmentFunction = roundedRectFragmentFunction
        self.glyphVertexFunction = glyphVertexFunction
        self.glyphFragmentFunction = glyphFragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(
        virtualControlsPresentation: VirtualControlsPresentation,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard presentation.logicalSize.width > 0,
              presentation.logicalSize.height > 0,
              let viewport = fullSurfaceViewport(from: presentation),
              let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        // Keep the controls above the 3D scene without writing or testing depth.
        encoder.setDepthStencilState(overlayDepthStencilState)

        switch virtualControlsPresentation {
        case .hidden:
            return
        case .sliders(let sliderPresentation):
            encodeSliderPresentation(
                sliderPresentation,
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        case .touchpad(let touchpadPresentation):
            encodeTouchpadPresentation(
                touchpadPresentation,
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }

    private func encodeSliderPresentation(
        _ sliderPresentation: SliderVirtualControlsPresentation,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        let layout = sliderPresentation.layout
        for axisLayout in layout.axisSliderLayouts {
            let axisState = sliderPresentation.axisState(for: axisLayout.kind)
            encodeRoundedRect(
                primitive: slotPrimitive(for: axisLayout),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
            if let fillPrimitive = axisFillPrimitive(axisLayout: axisLayout, axisState: axisState) {
                encodeRoundedRect(
                    primitive: fillPrimitive,
                    presentation: presentation,
                    colorPixelFormat: colorPixelFormat,
                    depthStencilPixelFormat: depthStencilPixelFormat,
                    into: encoder
                )
            }
            encodeCircle(
                primitive: axisThumbPrimitive(axisLayout: axisLayout, axisState: axisState),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }

        for buttonLayout in layout.buttonLayouts {
            let buttonState = sliderPresentation.buttonState(for: buttonLayout.kind)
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

    private func encodeTouchpadPresentation(
        _ touchpadPresentation: TouchpadVirtualControlsPresentation,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard touchpadPresentation.isVisible else {
            return
        }

        encodeRoundedRect(
            primitive: touchpadPadPrimitive(for: touchpadPresentation),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )

        if let anchorPrimitive = touchpadAnchorPrimitive(for: touchpadPresentation) {
            encodeCircle(
                primitive: anchorPrimitive,
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }

        if let indicatorPrimitive = touchpadIndicatorPrimitive(for: touchpadPresentation) {
            encodeCircle(
                primitive: indicatorPrimitive,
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
        setQuadVertices(on: encoder)
        setUniforms(uniforms, on: encoder)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
    }

    private func encodeRoundedRect(
        primitive: VirtualControlRoundedRectPrimitive,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = roundedRectPipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ),
              let uniforms = roundedRectUniforms(for: primitive, presentation: presentation) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        setQuadVertices(on: encoder)
        setUniforms(uniforms, on: encoder)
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
        setQuadVertices(on: encoder)
        setUniforms(uniforms, on: encoder)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.quadLocalPositions.count)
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

    private func setUniforms<Uniforms>(_ uniforms: Uniforms, on encoder: MTLRenderCommandEncoder) {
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

    private func roundedRectPipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = roundedRectPipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "VirtualControlsMetalPipeline.RoundedRect.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = roundedRectVertexFunction
        descriptor.fragmentFunction = roundedRectFragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            roundedRectPipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("VirtualControlsMetalPipeline failed to create rounded-rect pipeline state: \(error)")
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

    private func slotPrimitive(for axisLayout: VirtualAxisSliderLayout) -> VirtualControlRoundedRectPrimitive {
        VirtualControlRoundedRectPrimitive(
            frame: axisLayout.slotFrame,
            cornerRadius: min(axisLayout.slotFrame.width, axisLayout.slotFrame.height) * 0.5,
            fillColor: rgba(0.35, 0.35, 0.35, 0.18),
            strokeColor: rgba(0.28, 0.28, 0.28, 0.42),
            strokeWidth: 2
        )
    }

    private func axisFillPrimitive(
        axisLayout: VirtualAxisSliderLayout,
        axisState: VirtualAxisSliderState
    ) -> VirtualControlRoundedRectPrimitive? {
        guard let fillFrame = axisLayout.activeFillFrame(for: axisState.value) else {
            return nil
        }

        return VirtualControlRoundedRectPrimitive(
            frame: fillFrame,
            cornerRadius: min(fillFrame.width, fillFrame.height) * 0.5,
            fillColor: axisAccentColor(for: axisLayout.kind, alpha: 0.34)
        )
    }

    private func axisThumbPrimitive(
        axisLayout: VirtualAxisSliderLayout,
        axisState: VirtualAxisSliderState
    ) -> VirtualControlCirclePrimitive {
        let thumbCenter = axisState.thumbCenter == .zero
            ? axisLayout.thumbCenter(for: axisLayout.neutralValue)
            : axisState.thumbCenter
        let fillColor = axisState.isActive
            ? axisAccentColor(for: axisLayout.kind, alpha: 0.35)
            : rgba(0.32, 0.32, 0.32, 0.26)
        let strokeColor = axisState.isActive
            ? axisAccentColor(for: axisLayout.kind, alpha: 0.82)
            : rgba(0.26, 0.26, 0.26, 0.48)

        return VirtualControlCirclePrimitive(
            center: thumbCenter,
            radius: axisLayout.thumbRadius,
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

    private func touchpadPadPrimitive(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> VirtualControlRoundedRectPrimitive {
        let activity = Float(touchpadPresentation.activityMagnitude)
        let fillColor = touchpadPresentation.isActive
            ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.10 + activity * 0.08)
            : rgba(0.22, 0.22, 0.24, 0.10)
        let strokeColor = touchpadPresentation.isActive
            ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.48 + activity * 0.24)
            : rgba(0.30, 0.30, 0.33, 0.42)
        let minDimension = min(touchpadPresentation.padFrame.width, touchpadPresentation.padFrame.height)
        let cornerRadius = min(max(minDimension * 0.08, 18), 32)

        return VirtualControlRoundedRectPrimitive(
            frame: touchpadPresentation.padFrame,
            cornerRadius: cornerRadius,
            fillColor: fillColor,
            strokeColor: strokeColor,
            strokeWidth: 2
        )
    }

    private func touchpadAnchorPrimitive(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> VirtualControlCirclePrimitive? {
        guard touchpadPresentation.isActive else {
            return nil
        }

        let indicatorRadius = touchpadIndicatorRadius(for: touchpadPresentation)
        guard let anchorPoint = touchpadPresentation.clampedAnchorPoint(inset: indicatorRadius + 6) else {
            return nil
        }

        return VirtualControlCirclePrimitive(
            center: anchorPoint,
            radius: max(indicatorRadius * 0.72, 12),
            fillColor: rgba(1, 1, 1, 0.04),
            strokeColor: rgba(1, 1, 1, 0.30),
            strokeWidth: 2
        )
    }

    private func touchpadIndicatorPrimitive(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> VirtualControlCirclePrimitive? {
        guard touchpadPresentation.isActive else {
            return nil
        }

        let indicatorRadius = touchpadIndicatorRadius(for: touchpadPresentation)
        guard let currentPoint = touchpadPresentation.clampedCurrentPoint(inset: indicatorRadius + 6) else {
            return nil
        }

        let activity = Float(touchpadPresentation.activityMagnitude)
        return VirtualControlCirclePrimitive(
            center: currentPoint,
            radius: indicatorRadius,
            fillColor: rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.22 + activity * 0.20),
            strokeColor: rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.72 + activity * 0.18),
            strokeWidth: 2
        )
    }

    private func touchpadIndicatorRadius(
        for touchpadPresentation: TouchpadVirtualControlsPresentation
    ) -> CGFloat {
        let minDimension = min(touchpadPresentation.padFrame.width, touchpadPresentation.padFrame.height)
        return min(max(minDimension * 0.07, 18), 26)
    }

    private func axisAccentColor(for kind: VirtualAxisKind, alpha: Float) -> SIMD4<Float> {
        switch kind {
        case .steering:
            return rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, alpha)
        case .throttle:
            return rgba(52.0 / 255.0, 199.0 / 255.0, 89.0 / 255.0, alpha)
        case .brake:
            return rgba(1, 149.0 / 255.0, 0, alpha)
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

    private func roundedRectUniforms(
        for primitive: VirtualControlRoundedRectPrimitive,
        presentation: PresentationState
    ) -> VirtualControlsRoundedRectUniforms? {
        guard primitive.frame.width > 0,
              primitive.frame.height > 0,
              let centerClip = clipPoint(
                  for: CGPoint(x: primitive.frame.midX, y: primitive.frame.midY),
                  presentation: presentation
              ),
              let halfSizeClip = clipHalfSize(
                  for: CGSize(width: primitive.frame.width * 0.5, height: primitive.frame.height * 0.5),
                  presentation: presentation
              ) else {
            return nil
        }

        return VirtualControlsRoundedRectUniforms(
            centerClip: centerClip,
            halfSizeClip: halfSizeClip,
            halfSizePoints: SIMD2(Float(primitive.frame.width * 0.5), Float(primitive.frame.height * 0.5)),
            fillColor: primitive.fillColor,
            strokeColor: primitive.strokeColor,
            cornerRadiusPoints: Float(min(primitive.cornerRadius, min(primitive.frame.width, primitive.frame.height) * 0.5)),
            strokeWidthPoints: Float(min(max(primitive.strokeWidth, 0), min(primitive.frame.width, primitive.frame.height) * 0.5))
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
              let halfSizeClip = clipHalfSize(
                  for: CGSize(width: size * 0.5, height: size * 0.5),
                  presentation: presentation
              ) else {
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
