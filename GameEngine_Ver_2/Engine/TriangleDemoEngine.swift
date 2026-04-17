import Foundation

@MainActor
/// Temporary demo engine that proves the runtime-to-renderer handoff.
/// Stage 0 keeps it around as a known-good reference, but future car preview
/// and full racing gameplay should move into dedicated engines that still
/// publish their scene data through `RenderableEngineCore`.
/// Stage 2 leaves this type in place only as a compatibility fallback until the
/// mesh scene path replaces the legacy triangle renderer.
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let triangleColor: RenderTriangleColor
    private let angularVelocityRadiansPerSecond: Float
    private var rotationRadians: Float = 0

    init(
        clearColor: RenderClearColor = RenderClearColor(
            red: 0.08,
            green: 0.09,
            blue: 0.12,
            alpha: 1
        ),
        triangleVertices: [RenderTriangleVertex] = RenderTrianglePrimitive.unitTriangle.vertices,
        triangleColor: RenderTriangleColor = .accent,
        angularVelocityRadiansPerSecond: Float = .pi / 3
    ) {
        self.clearColor = clearColor
        self.triangleVertices = triangleVertices
        self.triangleColor = triangleColor
        self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
    }

    func update(deltaTime: TimeInterval, input: InputFrame) {
        advanceAnimation(deltaTime: deltaTime)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        advanceAnimation(deltaTime: deltaTime)
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        RenderFrameSnapshot(
            clearColor: clearColor,
            camera: nil,
            meshInstances: [],
            triangle: RenderTrianglePrimitive(
                vertices: triangleVertices,
                transform: RenderTransform2D(rotationRadians: rotationRadians),
                color: triangleColor
            )
        )
    }

    private func advanceAnimation(deltaTime: TimeInterval) {
        let deltaRadians = angularVelocityRadiansPerSecond * Float(deltaTime)
        rotationRadians = normalizedAngle(rotationRadians + deltaRadians)
    }

    private func normalizedAngle(_ angle: Float) -> Float {
        let fullTurn = Float.pi * 2
        var wrapped = angle.truncatingRemainder(dividingBy: fullTurn)

        if wrapped < 0 {
            wrapped += fullTurn
        }

        return wrapped
    }
}
