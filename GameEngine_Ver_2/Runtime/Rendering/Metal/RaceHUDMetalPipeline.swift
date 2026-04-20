import CoreGraphics
import Foundation
import Metal
import simd

private struct RaceHUDRoundedRectUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var halfSizePoints: SIMD2<Float>
    var fillColor: SIMD4<Float>
    var cornerRadiusPoints: Float
    var padding: SIMD3<Float> = .zero
}

private struct RaceHUDGlyphUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var color: SIMD4<Float>
    var glyphKind: UInt32
    var strokeHalfWidth: Float
    var padding: SIMD2<Float> = .zero
}

private struct RaceHUDRoundedRectPrimitive {
    var frame: CGRect
    var cornerRadius: CGFloat
    var fillColor: SIMD4<Float>
}

@MainActor
/// Dedicated Metal helper for the minimal race HUD. The contract stays separate
/// from virtual controls so lap/time/restart overlay work can evolve without
/// reusing gameplay input widgets or polluting `SceneMetalRenderer`.
final class RaceHUDMetalPipeline {
    private enum ShaderFunctionName {
        static let roundedRectVertex = "raceHUDRoundedRectVertexMain"
        static let roundedRectFragment = "raceHUDRoundedRectFragmentMain"
        static let glyphVertex = "raceHUDGlyphVertexMain"
        static let glyphFragment = "raceHUDGlyphFragmentMain"
    }

    private enum GlyphKind: UInt32 {
        case zero = 0
        case one = 1
        case two = 2
        case three = 3
        case four = 4
        case five = 5
        case six = 6
        case seven = 7
        case eight = 8
        case nine = 9
        case slash = 10
        case colon = 11
        case dot = 12
        case a = 13
        case e = 14
        case r = 15
        case s = 16
        case t = 17
    }

    private static let quadLocalPositions: [SIMD2<Float>] = [
        SIMD2(-1, -1),
        SIMD2(1, -1),
        SIMD2(-1, 1),
        SIMD2(1, 1)
    ]

    private let device: MTLDevice
    private let roundedRectVertexFunction: MTLFunction
    private let roundedRectFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var roundedRectPipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let roundedRectVertexFunction = library.makeFunction(name: ShaderFunctionName.roundedRectVertex),
              let roundedRectFragmentFunction = library.makeFunction(name: ShaderFunctionName.roundedRectFragment),
              let glyphVertexFunction = library.makeFunction(name: ShaderFunctionName.glyphVertex),
              let glyphFragmentFunction = library.makeFunction(name: ShaderFunctionName.glyphFragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("RaceHUDMetalPipeline requires RaceHUD.metal and an overlay depth state")
            return nil
        }

        self.device = device
        self.roundedRectVertexFunction = roundedRectVertexFunction
        self.roundedRectFragmentFunction = roundedRectFragmentFunction
        self.glyphVertexFunction = glyphVertexFunction
        self.glyphFragmentFunction = glyphFragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(
        hud: RenderRaceHUDSnapshot,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let layout = RaceHUDLayoutResolver.resolve(hud: hud, presentation: presentation),
              let viewport = fullSurfaceViewport(from: presentation),
              let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        encoder.setDepthStencilState(overlayDepthStencilState)

        encodeRoundedRect(
            primitive: RaceHUDRoundedRectPrimitive(
                frame: layout.lapPanelFrame,
                cornerRadius: layout.lapPanelFrame.height * 0.5,
                fillColor: rgba(0.08, 0.10, 0.13, 0.76)
            ),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeRoundedRect(
            primitive: RaceHUDRoundedRectPrimitive(
                frame: layout.timePanelFrame,
                cornerRadius: layout.timePanelFrame.height * 0.5,
                fillColor: rgba(0.08, 0.10, 0.13, 0.76)
            ),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )

        encodeText(
            text: "\(max(hud.currentLap, 1))/\(max(hud.targetLaps, 1))",
            in: layout.lapPanelFrame,
            color: rgba(0.96, 0.97, 0.99, 0.96),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeText(
            text: formattedElapsedTime(hud.elapsedTime),
            in: layout.timePanelFrame,
            color: rgba(0.96, 0.97, 0.99, 0.96),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )

        if let restartButtonFrame = layout.restartButtonFrame {
            encodeRoundedRect(
                primitive: RaceHUDRoundedRectPrimitive(
                    frame: restartButtonFrame,
                    cornerRadius: min(restartButtonFrame.height * 0.34, 18),
                    fillColor: rgba(0.95, 0.79, 0.24, 0.92)
                ),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
            encodeText(
                text: "RESTART",
                in: restartButtonFrame,
                color: rgba(0.12, 0.10, 0.08, 0.96),
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
        }
    }

    private func encodeRoundedRect(
        primitive: RaceHUDRoundedRectPrimitive,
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

    private func encodeText(
        text: String,
        in frame: CGRect,
        color: SIMD4<Float>,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        let glyphKinds = text.compactMap { glyphKind(for: $0) }
        guard !glyphKinds.isEmpty else {
            return
        }

        var glyphSize = min(frame.height * 0.5, 28)
        var spacing = glyphSize * 0.10
        let availableWidth = frame.width * 0.78
        var totalWidth = (CGFloat(glyphKinds.count) * glyphSize)
            + (CGFloat(max(glyphKinds.count - 1, 0)) * spacing)

        if totalWidth > availableWidth, totalWidth > 0 {
            let scale = availableWidth / totalWidth
            glyphSize *= scale
            spacing *= scale
            totalWidth = (CGFloat(glyphKinds.count) * glyphSize)
                + (CGFloat(max(glyphKinds.count - 1, 0)) * spacing)
        }

        let centerY = frame.midY
        var centerX = frame.midX - (totalWidth * 0.5) + (glyphSize * 0.5)

        for glyphKind in glyphKinds {
            encodeGlyph(
                kind: glyphKind,
                center: CGPoint(x: centerX, y: centerY),
                size: glyphSize,
                color: color,
                presentation: presentation,
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat,
                into: encoder
            )
            centerX += glyphSize + spacing
        }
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
        descriptor.label = "RaceHUDMetalPipeline.RoundedRect.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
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
            assertionFailure("RaceHUDMetalPipeline failed to create rounded-rect pipeline state: \(error)")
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
        descriptor.label = "RaceHUDMetalPipeline.Glyph.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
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
            assertionFailure("RaceHUDMetalPipeline failed to create glyph pipeline state: \(error)")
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
        descriptor.label = "RaceHUDMetalPipeline.OverlayDepth"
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

    private func roundedRectUniforms(
        for primitive: RaceHUDRoundedRectPrimitive,
        presentation: PresentationState
    ) -> RaceHUDRoundedRectUniforms? {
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

        return RaceHUDRoundedRectUniforms(
            centerClip: centerClip,
            halfSizeClip: halfSizeClip,
            halfSizePoints: SIMD2(Float(primitive.frame.width * 0.5), Float(primitive.frame.height * 0.5)),
            fillColor: primitive.fillColor,
            cornerRadiusPoints: Float(min(primitive.cornerRadius, min(primitive.frame.width, primitive.frame.height) * 0.5))
        )
    }

    private func glyphUniforms(
        kind: GlyphKind,
        center: CGPoint,
        size: CGFloat,
        color: SIMD4<Float>,
        presentation: PresentationState
    ) -> RaceHUDGlyphUniforms? {
        guard size > 0,
              let centerClip = clipPoint(for: center, presentation: presentation),
              let halfSizeClip = clipHalfSize(
                  for: CGSize(width: size * 0.5, height: size * 0.5),
                  presentation: presentation
              ) else {
            return nil
        }

        return RaceHUDGlyphUniforms(
            centerClip: centerClip,
            halfSizeClip: halfSizeClip,
            color: color,
            glyphKind: kind.rawValue,
            strokeHalfWidth: 0.145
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

    private func fullSurfaceScissorRect(from presentation: PresentationState) -> MTLScissorRect? {
        let drawableSize = presentation.resolvedDrawablePixelSize
        let width = Int(max(drawableSize.width.rounded(.down), 0))
        let height = Int(max(drawableSize.height.rounded(.down), 0))
        guard width > 0, height > 0 else {
            return nil
        }

        return MTLScissorRect(x: 0, y: 0, width: width, height: height)
    }

    private func formattedElapsedTime(_ elapsedTime: TimeInterval) -> String {
        let totalCentiseconds = max(Int((elapsedTime * 100).rounded()), 0)
        let minutes = totalCentiseconds / 6000
        let seconds = (totalCentiseconds / 100) % 60
        let centiseconds = totalCentiseconds % 100
        return String(format: "%02d:%02d.%02d", minutes, seconds, centiseconds)
    }

    private func glyphKind(for character: Character) -> GlyphKind? {
        switch character {
        case "0": return .zero
        case "1": return .one
        case "2": return .two
        case "3": return .three
        case "4": return .four
        case "5": return .five
        case "6": return .six
        case "7": return .seven
        case "8": return .eight
        case "9": return .nine
        case "/": return .slash
        case ":": return .colon
        case ".": return .dot
        case "A": return .a
        case "E": return .e
        case "R": return .r
        case "S": return .s
        case "T": return .t
        default:
            return nil
        }
    }

    private func rgba(_ red: Float, _ green: Float, _ blue: Float, _ alpha: Float) -> SIMD4<Float> {
        SIMD4(red, green, blue, alpha)
    }
}
