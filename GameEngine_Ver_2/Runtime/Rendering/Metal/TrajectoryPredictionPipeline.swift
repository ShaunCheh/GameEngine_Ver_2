import CoreGraphics
import Metal
import simd

private struct TrajectoryPredictionVertex {
    var worldPositionAndAge: SIMD4<Float>
    var edgeCoordinate: Float
    var padding: SIMD3<Float> = .zero
}

private struct TrajectoryPredictionUniforms {
    var clipFromWorld: simd_float4x4
    var baseColor: SIMD4<Float>
    var edgeSoftness: Float
    var ageFadeExponent: Float
    var padding: SIMD2<Float> = .zero
}

@MainActor
/// Scene-space Metal helper for the ground trajectory guide. Stage 4 keeps this
/// encode-only and renderer-agnostic so Stage 5 can plug it into the existing
/// SceneMetalRenderer without introducing a second overlay renderer path.
final class TrajectoryPredictionPipeline {
    private enum ShaderFunctionName {
        static let vertex = "trajectoryPredictionVertexMain"
        static let fragment = "trajectoryPredictionFragmentMain"
    }

    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private let depthStencilState: MTLDepthStencilState
    private var pipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment),
              let depthStencilState = Self.makeDepthStencilState(device: device) else {
            assertionFailure("TrajectoryPredictionPipeline requires TrajectoryPrediction.metal and a depth state")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
        self.depthStencilState = depthStencilState
    }

    func encode(
        predictedTrajectory: RenderPredictedTrajectorySnapshot,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = pipelineState(
                colorPixelFormat: colorPixelFormat,
                depthStencilPixelFormat: depthStencilPixelFormat
              ),
              let uniforms = uniforms(
                camera: camera,
                viewportSize: viewportRectPxTopLeft.size
              ),
              let vertices = stripVertices(for: predictedTrajectory) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        encoder.setDepthStencilState(depthStencilState)
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)

        vertices.withUnsafeBufferPointer { vertexBuffer in
            guard let baseAddress = vertexBuffer.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: vertexBuffer.count * MemoryLayout<TrajectoryPredictionVertex>.stride,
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

        encoder.drawPrimitives(
            type: .triangleStrip,
            vertexStart: 0,
            vertexCount: vertices.count
        )
    }

    private func pipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let cacheKey = cacheKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = pipelineStates[cacheKey] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "TrajectoryPredictionPipeline.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        configureAlphaBlending(for: descriptor.colorAttachments[0])

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            pipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("TrajectoryPredictionPipeline failed to create a render pipeline state: \(error)")
            return nil
        }
    }

    private func cacheKey(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> UInt {
        (UInt(colorPixelFormat.rawValue) << 32) | UInt(depthStencilPixelFormat.rawValue)
    }

    private static func makeDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "TrajectoryPredictionPipeline.Depth"
        descriptor.depthCompareFunction = .lessEqual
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

    private func uniforms(
        camera: RenderCamera3D,
        viewportSize: CGSize
    ) -> TrajectoryPredictionUniforms? {
        guard let cameraMatrices = SceneCameraMatrices(
            camera: camera,
            viewportSize: viewportSize
        ) else {
            return nil
        }

        return TrajectoryPredictionUniforms(
            clipFromWorld: cameraMatrices.clipFromWorld,
            baseColor: rgba(1.0, 0.62, 0.18, 0.88),
            edgeSoftness: 0.34,
            ageFadeExponent: 1.05
        )
    }

    private func stripVertices(
        for predictedTrajectory: RenderPredictedTrajectorySnapshot
    ) -> [TrajectoryPredictionVertex]? {
        let samples = predictedTrajectory.samples
        guard samples.count >= 2 else {
            return nil
        }

        let halfWidth = max(resolvedStripWidth(for: predictedTrajectory.style) * 0.5, 0.005)
        let groundOffset = max(predictedTrajectory.groundOffsetMeters, 0)

        var vertices: [TrajectoryPredictionVertex] = []
        vertices.reserveCapacity(samples.count * 2)

        for index in samples.indices {
            let tangent = resolvedTangent(at: index, samples: samples)
            let lateral = normalizedOrFallback(
                simd_cross(SIMD3<Float>(0, 1, 0), tangent),
                fallback: SIMD3<Float>(-1, 0, 0)
            )
            let basePosition = samples[index].worldPosition.simdValue
                + SIMD3<Float>(0, groundOffset, 0)
            let normalizedAge = clampedUnitValue(samples[index].normalizedAge)

            vertices.append(
                makeVertex(
                    worldPosition: basePosition + (lateral * halfWidth),
                    normalizedAge: normalizedAge,
                    edgeCoordinate: -1
                )
            )
            vertices.append(
                makeVertex(
                    worldPosition: basePosition - (lateral * halfWidth),
                    normalizedAge: normalizedAge,
                    edgeCoordinate: 1
                )
            )
        }

        return vertices.count >= 4 ? vertices : nil
    }

    private func resolvedStripWidth(
        for style: RenderPredictedTrajectoryStyle
    ) -> Float {
        switch style {
        case .centerLine(let widthMeters),
             .ribbon(let widthMeters):
            return max(widthMeters, 0.01)
        }
    }

    private func resolvedTangent(
        at index: Int,
        samples: [RenderPredictedTrajectorySample]
    ) -> SIMD3<Float> {
        let currentPosition = samples[index].worldPosition.simdValue
        let previousPosition = index > 0
            ? samples[index - 1].worldPosition.simdValue
            : currentPosition
        let nextPosition = index < (samples.count - 1)
            ? samples[index + 1].worldPosition.simdValue
            : currentPosition

        let neighborDirection = flattened(nextPosition - previousPosition)
        let sampleForward = flattened(samples[index].forward.simdValue)

        return normalizedOrFallback(
            neighborDirection,
            fallback: normalizedOrFallback(
                sampleForward,
                fallback: SIMD3<Float>(0, 0, -1)
            )
        )
    }

    private func flattened(_ vector: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(vector.x, 0, vector.z)
    }

    private func normalizedOrFallback(
        _ vector: SIMD3<Float>,
        fallback: SIMD3<Float>
    ) -> SIMD3<Float> {
        let lengthSquared = simd_length_squared(vector)
        guard lengthSquared > 0.000_001 else {
            return fallback
        }

        return simd_normalize(vector)
    }

    private func makeVertex(
        worldPosition: SIMD3<Float>,
        normalizedAge: Float,
        edgeCoordinate: Float
    ) -> TrajectoryPredictionVertex {
        TrajectoryPredictionVertex(
            worldPositionAndAge: SIMD4(
                worldPosition.x,
                worldPosition.y,
                worldPosition.z,
                normalizedAge
            ),
            edgeCoordinate: edgeCoordinate
        )
    }

    private func clampedUnitValue(_ value: Float) -> Float {
        Swift.min(Swift.max(value, 0), 1)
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
