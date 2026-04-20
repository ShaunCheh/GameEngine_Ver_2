# 20260420_220152_stage4_scene_camera_matrices_and_trajectory_pipeline

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 4：抽共享相机矩阵工具，并新增 `TrajectoryPredictionPipeline`”实施后，工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260420_220152` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild` 结果，以及验证过程中出现并已修复的 shader 编译问题；但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `4` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SceneCameraMatrices.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/TrajectoryPredictionPipeline.swift`
  - `GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段4源码修改在生成 markdown 记录前的真实工作树状态；其中 1 个文件为已跟踪修改，3 个文件为新建且未跟踪源码。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SceneCameraMatrices.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/TrajectoryPredictionPipeline.swift
?? GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal
```

```bash
# 文件路径: 项目根目录（阶段4已跟踪源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift"
# 功能说明: 统计本轮已跟踪文件的真实增量规模；注意 3 个新建且未跟踪文件不会出现在这份 diff stat 中。
 .../Runtime/Rendering/Metal/MeshPipeline.swift     | 77 ++--------------------
 1 file changed, 7 insertions(+), 70 deletions(-)
```

从当前 changes 看，这一轮不是正式接线 `SceneMetalRenderer`，而是先把阶段5需要的底层 scene 渲染能力准备好：

- 从 `MeshPipeline` 抽出共享 3D 相机矩阵工具
- 新增独立的 `TrajectoryPredictionPipeline`
- 新增 `TrajectoryPrediction.metal`
- 统一采用 world-space `triangleStrip` 几何策略

而本轮刻意不做的是：

- 不修改 `SceneMetalRenderer`
- 不修改 `iOSViewController`
- 不修改 `macOSViewController`
- 不让轨迹在运行时立即显示出来

## 1. `SceneCameraMatrices.swift`：把 3D 相机数学从 `MeshPipeline` 中抽出

在修改前，项目里并没有独立的 scene camera 数学工具；`MeshPipeline` 自己维护：

- `viewMatrix(for:)`
- `projectionMatrix(for:aspect:)`
- `normalizedOrFallback(...)`
- `RenderVector3.simdValue`

这意味着如果后续再新增一个 world-space pipeline，就很容易复制出第二套相机公式。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneCameraMatrices.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，3D scene camera 的 view/projection 计算仍然内嵌在 MeshPipeline 内部。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneCameraMatrices.swift
// 函数/作用域: SceneCameraMatrices.init(camera:viewportSize:) / viewMatrix(for:) / projectionMatrix(for:aspect:) / normalizedOrFallback(...) / RenderVector3.simdValue
// 修改后功能: 抽出共享的 3D 相机矩阵工具，让所有 world-space pipeline 复用同一套 look-at 与 projection 语义。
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
        // ... 使用统一的 look-at 语义计算 right / correctedUp / forward ...
    }

    private static func projectionMatrix(
        for camera: RenderCamera3D,
        aspect: Float
    ) -> simd_float4x4 {
        // ... 统一处理 aspect / nearZ / farZ / vertical FOV 的约束 ...
    }
}

extension RenderVector3 {
    var simdValue: SIMD3<Float> {
        SIMD3(x, y, z)
    }
}
```

这一部分真实解决的是：

1. `MeshPipeline` 不再是 3D 相机数学的唯一宿主。
2. 轨迹预测 pipeline 可以直接复用和 mesh scene 完全一致的相机矩阵。
3. `RenderVector3 -> SIMD3` 的转换也从具体 pipeline 中抽离出来，避免后续重复定义。

## 2. `MeshPipeline.swift`：改为复用共享相机矩阵工具

在修改前，`MeshPipeline.frameUniforms(...)` 会自己判断 viewport 是否有效，然后现场计算：

- `aspect`
- `projectionMatrix(for:aspect:)`
- `viewMatrix(for:)`

同时整个文件底部还带着一整套相机与向量辅助函数。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: frameUniforms(...) / viewMatrix(for:) / projectionMatrix(for:aspect:) / normalizedOrFallback(...) / RenderVector3.simdValue
// 修改前功能: MeshPipeline 独占 3D 相机矩阵计算与向量归一化逻辑，后续新增 scene primitive 时容易复制出第二套数学实现。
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

private func viewMatrix(for camera: RenderCamera3D) -> simd_float4x4 { /* ... */ }
private func projectionMatrix(for camera: RenderCamera3D, aspect: Float) -> simd_float4x4 { /* ... */ }
private func normalizedOrFallback(_ vector: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> { /* ... */ }

private extension RenderVector3 {
    var simdValue: SIMD3<Float> { SIMD3(x, y, z) }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift
// 函数/作用域: frameUniforms(...)
// 修改后功能: MeshPipeline 只保留 mesh 自己的 model/object/normal 计算，camera view/projection 改为统一复用 SceneCameraMatrices。
private func frameUniforms(
    for meshInstance: RenderMeshInstance,
    objectTransform: RenderTransform3D,
    objectPivot: SIMD3<Float>?,
    camera: RenderCamera3D,
    viewportSize: CGSize
) -> MeshFrameUniforms? {
    let worldFromAsset = modelMatrix(for: meshInstance.transform)
    let assetFromObject = objectTransformMatrix(
        for: objectTransform,
        around: objectPivot ?? .zero
    )
    let worldFromModel = worldFromAsset * assetFromObject
    guard let cameraMatrices = SceneCameraMatrices(
        camera: camera,
        viewportSize: viewportSize
    ) else {
        return nil
    }

    return MeshFrameUniforms(
        clipFromModel: cameraMatrices.clipFromWorld * worldFromModel,
        worldNormalFromModel: normalMatrix(from: worldFromModel)
    )
}
```

这一步落下来的关键点是：

1. `MeshPipeline` 现在明确只负责 mesh 自己的 world/model/normal 计算。
2. `viewMatrix` / `projectionMatrix` / `normalizedOrFallback` / `RenderVector3.simdValue` 都已经从 `MeshPipeline` 中移除。
3. 后续 `TrajectoryPredictionPipeline` 和 mesh scene 使用的是同一套 `clipFromWorld` 语义，不会因为复制代码而逐渐漂移。

## 3. `TrajectoryPredictionPipeline.swift`：新增 scene-space 轨迹 strip pipeline

在修改前，项目里还没有任何 world-space pipeline 专门消费 `RenderPredictedTrajectorySnapshot`。也就是说，虽然阶段3已经冻结了 render contract，但 Metal 侧还没有一条 pipeline 能把样本扩成几何。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrajectoryPredictionPipeline.swift
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，renderer 侧尚无任何 pipeline 可以把 predictedTrajectory 样本扩成可绘制的 scene-space strip。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrajectoryPredictionPipeline.swift
// 函数/作用域: encode(...) / uniforms(...) / stripVertices(for:) / resolvedStripWidth(for:) / resolvedTangent(at:samples:) / makeDepthStencilState(device:)
// 修改后功能: 新增独立的 scene-space trajectory pipeline，把中心样本扩成 triangle strip，并统一 centerLine / ribbon 两种样式的几何与深度语义。
final class TrajectoryPredictionPipeline {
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
        // ... 上传 strip 顶点与 uniforms，并以 triangleStrip 方式绘制 ...
    }

    private static func makeDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "TrajectoryPredictionPipeline.Depth"
        descriptor.depthCompareFunction = .lessEqual
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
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
            baseColor: rgba(0.45, 0.86, 1.0, 0.74),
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

        for index in samples.indices {
            let tangent = resolvedTangent(at: index, samples: samples)
            let lateral = normalizedOrFallback(
                simd_cross(SIMD3<Float>(0, 1, 0), tangent),
                fallback: SIMD3<Float>(-1, 0, 0)
            )
            // ... 把每个中心样本扩成 strip 左右两个顶点，并携带 normalizedAge / edgeCoordinate ...
        }
        return vertices.count >= 4 ? vertices : nil
    }
}
```

这里真实发生的变化是：

1. `centerLine` 和 `ribbon` 没有分裂成两条 pipeline，而是共享同一套 strip 顶点生成逻辑，只通过宽度区分。
2. 轨迹几何不走 line primitive，而是统一走 `triangleStrip`。
3. 深度语义按计划使用：
   - `depthCompareFunction = .lessEqual`
   - `isDepthWriteEnabled = false`
4. 顶点里带上了：
   - `worldPosition`
   - `normalizedAge`
   - `edgeCoordinate`
5. pipeline 本身仍然是 encode-only helper，还没有在本阶段接进 `SceneMetalRenderer`。

## 4. `TrajectoryPrediction.metal`：新增轨迹预测 shader

在修改前，还没有任何 Metal shader 专门处理轨迹 strip 的顶点与渐隐。

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal
// 函数/作用域: 整个文件
// 修改前功能: 文件不存在，Metal 侧还没有用于地面轨迹预测的 vertex/fragment shader。
// 文件不存在
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal
// 函数/作用域: trajectoryPredictionVertexMain / trajectoryPredictionFragmentMain
// 修改后功能: 新增轨迹 strip shader，负责 world-space 顶点变换、沿轨迹方向渐隐，以及基于 edgeCoordinate 的轻度边缘柔化。
vertex TrajectoryPredictionRasterizerData trajectoryPredictionVertexMain(
    constant TrajectoryPredictionVertex *vertices [[buffer(0)]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TrajectoryPredictionRasterizerData out;
    TrajectoryPredictionVertex trajectoryVertex = vertices[vertexID];
    out.position = uniforms.clipFromWorld * float4(trajectoryVertex.worldPositionAndAge.xyz, 1.0);
    out.normalizedAge = trajectoryVertex.worldPositionAndAge.w;
    out.edgeCoordinate = trajectoryVertex.edgeCoordinate;
    return out;
}

fragment float4 trajectoryPredictionFragmentMain(
    TrajectoryPredictionRasterizerData in [[stage_in]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(0)]]
) {
    float normalizedAge = clamp(in.normalizedAge, 0.0, 1.0);
    float ageFadeExponent = max(uniforms.ageFadeExponent, 0.001);
    float ageAlpha = pow(max(1.0 - normalizedAge, 0.0), ageFadeExponent);

    float edgeDistance = clamp(abs(in.edgeCoordinate), 0.0, 1.0);
    float edgeSoftStart = clamp(1.0 - uniforms.edgeSoftness, 0.0, 1.0);
    float edgeAlpha = 1.0 - smoothstep(edgeSoftStart, 1.0, edgeDistance);

    float alpha = uniforms.baseColor.a * ageAlpha * edgeAlpha;
    return float4(uniforms.baseColor.rgb, alpha);
}
```

这一部分落下来的关键点是：

1. vertex shader 只做世界坐标到 clip-space 的统一变换，并把 `normalizedAge` / `edgeCoordinate` 继续传给 fragment。
2. fragment shader 同时处理两类 alpha：
   - 沿轨迹方向的年龄渐隐
   - 沿 strip 宽度方向的边缘柔化
3. 这一步已经具备第一版视觉能力，但仍未在本阶段接到 scene render path 上。

## 5. 验证过程中的一次真实回修：修正 shader 局部变量命名冲突

阶段4第一次跑 iOS/macOS 构建时，`TrajectoryPrediction.metal` 的 vertex shader 曾写成：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal
// 函数/作用域: trajectoryPredictionVertexMain
// 修改前功能: 首次写法把局部变量命名为 vertex，触发 Metal 关键字冲突，导致 shader 编译失败。
vertex TrajectoryPredictionRasterizerData trajectoryPredictionVertexMain(
    constant TrajectoryPredictionVertex *vertices [[buffer(0)]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TrajectoryPredictionRasterizerData out;
    TrajectoryPredictionVertex vertex = vertices[vertexID];
    out.position = uniforms.clipFromWorld * float4(vertex.worldPositionAndAge.xyz, 1.0);
    out.normalizedAge = vertex.worldPositionAndAge.w;
    out.edgeCoordinate = vertex.edgeCoordinate;
    return out;
}
```

随后把局部变量名改成 `trajectoryVertex`，形成当前实际落地代码：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal
// 函数/作用域: trajectoryPredictionVertexMain
// 修改后功能: 避开 Metal 关键字冲突后，vertex shader 可以正常编译并继续传递 worldPositionAndAge / edgeCoordinate。
vertex TrajectoryPredictionRasterizerData trajectoryPredictionVertexMain(
    constant TrajectoryPredictionVertex *vertices [[buffer(0)]],
    constant TrajectoryPredictionUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    TrajectoryPredictionRasterizerData out;
    TrajectoryPredictionVertex trajectoryVertex = vertices[vertexID];
    out.position = uniforms.clipFromWorld * float4(trajectoryVertex.worldPositionAndAge.xyz, 1.0);
    out.normalizedAge = trajectoryVertex.worldPositionAndAge.w;
    out.edgeCoordinate = trajectoryVertex.edgeCoordinate;
    return out;
}
```

也就是说，本轮阶段4除了新增功能代码外，还包含了一次真实的 shader 编译回修；最终 worktree 里保留下来的是修正后的版本。

## 本阶段边界是否按计划收住

从当前实现看，阶段4的边界仍然是对的：

1. 共享相机矩阵工具已经抽出，`MeshPipeline` 和后续轨迹 pipeline 可以复用。
2. `TrajectoryPredictionPipeline` 已经具备独立绘制 scene-space 轨迹的能力。
3. `SceneMetalRenderer` 还没有修改，因此本阶段仍属于“能力准备完成，但尚未正式接线”。

## 验证结果

```bash
# 文件路径: 阶段4验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮新增/修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/Metal/SceneCameraMatrices.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/TrajectoryPredictionPipeline.swift -> 无新增问题
GameEngine_Ver_2/Shaders/TrajectoryPrediction.metal -> 无新增问题
```

```bash
# 文件路径: 项目根目录（第一次 iOS/macOS 构建）
# 函数/命令: xcodebuild ... build
# 功能说明: 阶段4首次验证时发现新 shader 的局部变量命名与 Metal 关键字冲突，随后已回修。
Result: Build Failed
Failure: TrajectoryPrediction.metal 中 "TrajectoryPredictionVertex vertex = vertices[vertexID];" 触发关键字冲突
Fix: 把局部变量名从 vertex 改为 trajectoryVertex
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建，回修后）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 回归确认阶段4的共享相机矩阵工具、trajectory pipeline 与 shader 已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建，回修后）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段4没有破坏 macOS 目标的编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 阶段4源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 本轮 worktree 中，源码层面包含 `1` 个已跟踪文件修改和 `3` 个新的源码文件。
- 本轮仍未接入 `SceneMetalRenderer`，因此运行时显示接线仍属于后续阶段工作。
- 生成本记录后，`commit_records/20260420_220152_stage4_scene_camera_matrices_and_trajectory_pipeline.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
