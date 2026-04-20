import CoreGraphics
import simd

/// Shared scene-camera math for world-space Metal pipelines. Stage 4 extracts
/// this from MeshPipeline so later scene primitives can reuse the exact same
/// look-at and projection semantics instead of drifting into parallel formulas.
struct SceneCameraMatrices {
    var viewFromWorld: simd_float4x4
    var clipFromWorld: simd_float4x4

    init?(
        camera: RenderCamera3D,
        viewportSize: CGSize
    ) {
        guard viewportSize.width > 0, viewportSize.height > 0 else {
            return nil
        }

        let viewFromWorld = Self.viewMatrix(for: camera)
        let aspect = Float(viewportSize.width / viewportSize.height)
        let clipFromWorld = Self.projectionMatrix(
            for: camera,
            aspect: aspect
        ) * viewFromWorld

        self.viewFromWorld = viewFromWorld
        self.clipFromWorld = clipFromWorld
    }

    private static func viewMatrix(for camera: RenderCamera3D) -> simd_float4x4 {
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

    private static func projectionMatrix(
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

    private static func normalizedOrFallback(
        _ vector: SIMD3<Float>,
        fallback: SIMD3<Float>
    ) -> SIMD3<Float> {
        let lengthSquared = simd_length_squared(vector)
        guard lengthSquared > 0.000_001 else {
            return fallback
        }

        return simd_normalize(vector)
    }
}

extension RenderVector3 {
    var simdValue: SIMD3<Float> {
        SIMD3(x, y, z)
    }
}
