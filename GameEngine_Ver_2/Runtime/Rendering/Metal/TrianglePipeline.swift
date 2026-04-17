import CoreGraphics
import Foundation
import Metal
import simd

struct TriangleUniforms {
    var clipFromModel: simd_float3x3
    var color: SIMD4<Float>
}

@MainActor
// Pure GPU helper for scene primitives. Higher-level renderer composition stays
// outside this type so the same pipeline can be reused by different drawers.
final class TrianglePipeline {
    private enum ShaderFunctionName {
        static let vertex = "triangleVertexMain"
        static let fragment = "triangleFragmentMain"
    }

    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var pipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("TrianglePipeline requires Triangle.metal and an overlay depth state to be available")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(
        triangle: RenderTrianglePrimitive,
        viewportRectPxTopLeft: CGRect,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard triangle.vertices.count == 3,
              let pipelineState = pipelineState(
                  colorPixelFormat: colorPixelFormat,
                  depthStencilPixelFormat: depthStencilPixelFormat
              ),
              let uniforms = uniforms(for: triangle, viewportSize: viewportRectPxTopLeft.size) else {
            return
        }

        encoder.setRenderPipelineState(pipelineState)
        // Keep the 2D fallback isolated from scene depth while sharing the pass.
        encoder.setDepthStencilState(overlayDepthStencilState)

        triangle.vertices.withUnsafeBufferPointer { vertexBuffer in
            guard let baseAddress = vertexBuffer.baseAddress else {
                return
            }

            encoder.setVertexBytes(
                baseAddress,
                length: vertexBuffer.count * MemoryLayout<RenderTriangleVertex>.stride,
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
        }

        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: triangle.vertices.count)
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

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.label = "TrianglePipeline.\(colorPixelFormat.rawValue).\(depthStencilPixelFormat.rawValue)"
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        pipelineDescriptor.depthAttachmentPixelFormat = depthStencilPixelFormat

        do {
            let pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
            pipelineStates[cacheKey] = pipelineState
            return pipelineState
        } catch {
            assertionFailure("TrianglePipeline failed to create a render pipeline state: \(error)")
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
        descriptor.label = "TrianglePipeline.OverlayDepth"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
    }

    private func uniforms(
        for triangle: RenderTrianglePrimitive,
        viewportSize: CGSize
    ) -> TriangleUniforms? {
        guard viewportSize.width > 0, viewportSize.height > 0 else {
            return nil
        }

        return TriangleUniforms(
            clipFromModel: aspectCorrectionMatrix(for: viewportSize) * modelMatrix(for: triangle.transform),
            color: triangle.color.simdValue
        )
    }

    private func aspectCorrectionMatrix(for viewportSize: CGSize) -> simd_float3x3 {
        let width = Float(viewportSize.width)
        let height = Float(viewportSize.height)
        let xScale = min(height / width, 1)
        let yScale = min(width / height, 1)

        // Keep the triangle visually proportional across wide and tall viewports.
        return simd_float3x3(
            SIMD3<Float>(xScale, 0, 0),
            SIMD3<Float>(0, yScale, 0),
            SIMD3<Float>(0, 0, 1)
        )
    }

    private func modelMatrix(for transform: RenderTransform2D) -> simd_float3x3 {
        let cosine = cos(transform.rotationRadians)
        let sine = sin(transform.rotationRadians)

        return simd_float3x3(
            SIMD3<Float>(transform.scaleX * cosine, transform.scaleX * sine, 0),
            SIMD3<Float>(-transform.scaleY * sine, transform.scaleY * cosine, 0),
            SIMD3<Float>(transform.translationX, transform.translationY, 1)
        )
    }
}
