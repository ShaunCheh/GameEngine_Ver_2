import CoreGraphics
import Metal
import simd

private struct MeshFrameUniforms {
    var clipFromModel: simd_float4x4
    var worldNormalFromModel: simd_float3x3
    var padding: SIMD3<Float> = .zero
}

private struct MeshMaterialUniforms {
    var baseColor: SIMD4<Float>
}

@MainActor
/// Encodes indexed mesh draws for the scene renderer while staying ignorant of
/// frame scheduling, drawable ownership, and bundle lookup. That separation is
/// what lets the project grow from one preview car into multi-car races,
/// streamed tracks, object-level vehicle articulation, and additional passes
/// without turning this type into a host view or runtime coordinator.
final class MeshPipeline {
    private enum ShaderFunctionName {
        static let vertex = "meshVertexMain"
        static let fragment = "meshFragmentMain"
    }

    private struct PipelineStateKey: Hashable {
        var colorPixelFormat: MTLPixelFormat
        var depthStencilPixelFormat: MTLPixelFormat
    }

    private enum ObjectDrawState {
        case hidden
        case visible(MeshFrameUniforms)
    }

    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private let depthStencilState: MTLDepthStencilState
    private var pipelineStates: [PipelineStateKey: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment),
              let depthStencilState = Self.makeDepthStencilState(device: device) else {
            assertionFailure("MeshPipeline requires Mesh.metal and a depth state to be available")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
        self.depthStencilState = depthStencilState
    }

    /// Encodes the actual indexed mesh draws for one scene instance. The caller
    /// remains responsible for choosing when this happens inside the combined
    /// host-owned pass; this pipeline only translates immutable scene data plus
    /// cached GPU resources into Metal state and draw commands.
    func encode(
        meshAsset: MeshAssetStore.GPUAsset,
        meshInstance: RenderMeshInstance,
        camera: RenderCamera3D,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pipelineState = pipelineState(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        ) else {
            return
        }

        let hiddenSubmeshIDs = Set(
            meshInstance.submeshOverrides
                .filter(\.isHidden)
                .map(\.submeshID)
        )
        let objectOverridesByID = meshInstance.objectOverrides.reduce(
            into: [String: RenderMeshObjectOverride]()
        ) { partialResult, objectOverride in
            partialResult[objectOverride.objectID] = objectOverride
        }
        var objectDrawStates: [String: ObjectDrawState] = [:]

        encoder.setRenderPipelineState(pipelineState)
        encoder.setDepthStencilState(depthStencilState)
        encoder.setCullMode(.none)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setVertexBuffer(meshAsset.vertexBuffer, offset: 0, index: 0)

        for submesh in meshAsset.submeshes where !hiddenSubmeshIDs.contains(submesh.id) {
            let drawState: ObjectDrawState
            if let cachedDrawState = objectDrawStates[submesh.objectID] {
                drawState = cachedDrawState
            } else {
                let objectOverride = objectOverridesByID[submesh.objectID]
                let resolvedDrawState: ObjectDrawState
                if objectOverride?.isHidden == true {
                    resolvedDrawState = .hidden
                } else if let frameUniforms = frameUniforms(
                    for: meshInstance,
                    objectTransform: objectOverride?.transform ?? .identity,
                    objectPivot: meshAsset.objectPivotsByID[submesh.objectID],
                    camera: camera,
                    viewportSize: viewportRectPxTopLeft.size
                ) {
                    resolvedDrawState = .visible(frameUniforms)
                } else {
                    continue
                }

                objectDrawStates[submesh.objectID] = resolvedDrawState
                drawState = resolvedDrawState
            }

            guard case .visible(let frameUniforms) = drawState else {
                continue
            }

            withUnsafeBytes(of: frameUniforms) { uniformBytes in
                guard let baseAddress = uniformBytes.baseAddress else {
                    return
                }

                encoder.setVertexBytes(
                    baseAddress,
                    length: uniformBytes.count,
                    index: 1
                )
            }

            var materialUniforms = MeshMaterialUniforms(baseColor: submesh.baseColor)
            withUnsafeBytes(of: &materialUniforms) { uniformBytes in
                guard let baseAddress = uniformBytes.baseAddress else {
                    return
                }

                encoder.setFragmentBytes(
                    baseAddress,
                    length: uniformBytes.count,
                    index: 0
                )
            }

            encoder.drawIndexedPrimitives(
                type: .triangle,
                indexCount: submesh.indexCount,
                indexType: .uint32,
                indexBuffer: meshAsset.indexBuffer,
                indexBufferOffset: submesh.indexBufferOffset
            )
        }
    }

    private func pipelineState(
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        let key = PipelineStateKey(
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
        if let pipelineState = pipelineStates[key] {
            return pipelineState
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "MeshPipeline.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: descriptor)
            pipelineStates[key] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("MeshPipeline failed to create a render pipeline state: \(error)")
            return nil
        }
    }

    private func frameUniforms(
        for meshInstance: RenderMeshInstance,
        objectTransform: RenderTransform3D,
        objectPivot: SIMD3<Float>?,
        camera: RenderCamera3D,
        viewportSize: CGSize
    ) -> MeshFrameUniforms? {
        guard viewportSize.width > 0, viewportSize.height > 0 else {
            return nil
        }

        let worldFromAsset = modelMatrix(for: meshInstance.transform)
        let assetFromObject = objectTransformMatrix(
            for: objectTransform,
            around: objectPivot ?? .zero
        )
        let worldFromModel = worldFromAsset * assetFromObject
        let aspect = Float(viewportSize.width / viewportSize.height)
        let clipFromWorld = projectionMatrix(for: camera, aspect: aspect) * viewMatrix(for: camera)

        return MeshFrameUniforms(
            clipFromModel: clipFromWorld * worldFromModel,
            worldNormalFromModel: normalMatrix(from: worldFromModel)
        )
    }

    private func objectTransformMatrix(
        for transform: RenderTransform3D,
        around pivot: SIMD3<Float>
    ) -> simd_float4x4 {
        translationMatrix(for: pivot)
            * modelMatrix(for: transform)
            * translationMatrix(for: -pivot)
    }

    private func modelMatrix(for transform: RenderTransform3D) -> simd_float4x4 {
        translationMatrix(for: transform.translation)
            * rotationMatrix(for: transform)
            * scaleMatrix(for: transform.scale)
    }

    private func rotationMatrix(for transform: RenderTransform3D) -> simd_float4x4 {
        switch transform.rotationOrder {
        case .zThenYThenX:
            return rotationZMatrix(radians: transform.rotationEulerRadians.z)
                * rotationYMatrix(radians: transform.rotationEulerRadians.y)
                * rotationXMatrix(radians: transform.rotationEulerRadians.x)
        case .yThenZThenX:
            return rotationYMatrix(radians: transform.rotationEulerRadians.y)
                * rotationZMatrix(radians: transform.rotationEulerRadians.z)
                * rotationXMatrix(radians: transform.rotationEulerRadians.x)
        }
    }

    private func viewMatrix(for camera: RenderCamera3D) -> simd_float4x4 {
        let eye = camera.position.simdValue
        let target = camera.target.simdValue
        let preferredUp = camera.up.simdValue

        let forward = normalizedOrFallback(target - eye, fallback: SIMD3(0, 0, -1))
        let fallbackUp = normalizedOrFallback(preferredUp, fallback: SIMD3(0, 1, 0))
        let right = normalizedOrFallback(
            simd_cross(forward, fallbackUp),
            fallback: SIMD3(1, 0, 0)
        )
        let correctedUp = normalizedOrFallback(
            simd_cross(right, forward),
            fallback: SIMD3(0, 1, 0)
        )

        return simd_float4x4(
            SIMD4(right.x, correctedUp.x, -forward.x, 0),
            SIMD4(right.y, correctedUp.y, -forward.y, 0),
            SIMD4(right.z, correctedUp.z, -forward.z, 0),
            SIMD4(-simd_dot(right, eye), -simd_dot(correctedUp, eye), simd_dot(forward, eye), 1)
        )
    }

    private func projectionMatrix(
        for camera: RenderCamera3D,
        aspect: Float
    ) -> simd_float4x4 {
        let clampedAspect = max(aspect, 0.01)
        let clampedNearZ = max(camera.nearZ, 0.001)
        let clampedFarZ = max(camera.farZ, clampedNearZ + 0.1)
        let clampedVerticalFieldOfView = min(max(camera.verticalFieldOfViewRadians, 0.1), .pi * 0.9)
        let yScale = 1 / tan(clampedVerticalFieldOfView * 0.5)
        let xScale = yScale / clampedAspect
        let zScale = clampedFarZ / (clampedNearZ - clampedFarZ)
        let wzScale = (clampedNearZ * clampedFarZ) / (clampedNearZ - clampedFarZ)

        return simd_float4x4(
            SIMD4(xScale, 0, 0, 0),
            SIMD4(0, yScale, 0, 0),
            SIMD4(0, 0, zScale, -1),
            SIMD4(0, 0, wzScale, 0)
        )
    }

    private func normalMatrix(from worldFromModel: simd_float4x4) -> simd_float3x3 {
        let upperLeft = simd_float3x3(
            SIMD3(worldFromModel.columns.0.x, worldFromModel.columns.0.y, worldFromModel.columns.0.z),
            SIMD3(worldFromModel.columns.1.x, worldFromModel.columns.1.y, worldFromModel.columns.1.z),
            SIMD3(worldFromModel.columns.2.x, worldFromModel.columns.2.y, worldFromModel.columns.2.z)
        )
        let determinant = simd_determinant(upperLeft)
        guard abs(determinant) > 0.000_001 else {
            return matrix_identity_float3x3
        }

        return upperLeft.inverse.transpose
    }

    private func translationMatrix(for translation: RenderVector3) -> simd_float4x4 {
        simd_float4x4(
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(translation.x, translation.y, translation.z, 1)
        )
    }

    private func translationMatrix(for translation: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(
            SIMD4(1, 0, 0, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(translation.x, translation.y, translation.z, 1)
        )
    }

    private func scaleMatrix(for scale: RenderVector3) -> simd_float4x4 {
        simd_float4x4(
            SIMD4(scale.x, 0, 0, 0),
            SIMD4(0, scale.y, 0, 0),
            SIMD4(0, 0, scale.z, 0),
            SIMD4(0, 0, 0, 1)
        )
    }

    private func rotationXMatrix(radians: Float) -> simd_float4x4 {
        let cosine = cos(radians)
        let sine = sin(radians)

        return simd_float4x4(
            SIMD4(1, 0, 0, 0),
            SIMD4(0, cosine, sine, 0),
            SIMD4(0, -sine, cosine, 0),
            SIMD4(0, 0, 0, 1)
        )
    }

    private func rotationYMatrix(radians: Float) -> simd_float4x4 {
        let cosine = cos(radians)
        let sine = sin(radians)

        return simd_float4x4(
            SIMD4(cosine, 0, -sine, 0),
            SIMD4(0, 1, 0, 0),
            SIMD4(sine, 0, cosine, 0),
            SIMD4(0, 0, 0, 1)
        )
    }

    private func rotationZMatrix(radians: Float) -> simd_float4x4 {
        let cosine = cos(radians)
        let sine = sin(radians)

        return simd_float4x4(
            SIMD4(cosine, sine, 0, 0),
            SIMD4(-sine, cosine, 0, 0),
            SIMD4(0, 0, 1, 0),
            SIMD4(0, 0, 0, 1)
        )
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

    private static func makeDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "MeshPipeline.Depth"
        descriptor.depthCompareFunction = .less
        descriptor.isDepthWriteEnabled = true
        return device.makeDepthStencilState(descriptor: descriptor)
    }
}

private extension RenderVector3 {
    var simdValue: SIMD3<Float> {
        SIMD3(x, y, z)
    }
}
