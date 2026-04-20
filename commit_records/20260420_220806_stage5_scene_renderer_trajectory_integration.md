# 20260420_220806_stage5_scene_renderer_trajectory_integration

## 记录范围

- 本文件如实记录 `@.cursor/plans/地面轨迹预测方案二_5c2d8f91.plan.md` 的“阶段 5：正式接入 `SceneMetalRenderer`”实施后，工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260420_220806` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动只集中在 `1` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段5源码修改在生成 markdown 记录前的真实工作树状态；本轮只有 SceneMetalRenderer 一个已跟踪文件处于修改状态。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
```

```bash
# 文件路径: 项目根目录（阶段5源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift"
# 功能说明: 统计本轮阶段5的真实源码增量规模，确认接线工作只落在 SceneMetalRenderer 内部。
 .../Rendering/Metal/SceneMetalRenderer.swift       | 80 +++++++++++++++++++---
 1 file changed, 71 insertions(+), 9 deletions(-)
```

从当前 changes 看，这一轮不是继续改 `TrajectoryPredictionPipeline`，也不是去碰平台层，而是把阶段4已经准备好的 scene-space 轨迹 pipeline 正式接到现有主 scene pass 中：

- 在 `SceneMetalRenderer` 内持有 `TrajectoryPredictionPipeline`
- 放宽 3D scene 的进入条件
- 在 mesh scene 编码后追加 trajectory 编码
- 保持 `.gameplay -> mainViewport` 的 viewport 规则和 `triangle` fallback 语义不变

本轮刻意不做的是：

- 不修改 `TrajectoryPredictionPipeline.swift`
- 不修改 `iOSViewController.swift`
- 不修改 `macOSViewController.swift`
- 不新增独立 overlay renderer

## 1. `SceneMetalRenderer.swift`：初始化时接入 `TrajectoryPredictionPipeline`

在修改前，`SceneMetalRenderer` 只持有：

- `TrianglePipeline`
- `MeshPipeline`
- `MeshAssetStore`

初始化时也只检查 triangle 和 mesh 两条 pipeline 是否可用。也就是说，即便阶段4已经新增了 `TrajectoryPredictionPipeline`，当前 renderer 仍然不会去创建它。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer / init(device:assetCatalogResult:)
// 修改前功能: SceneMetalRenderer 只初始化 triangle 与 mesh 两条 pipeline，尚未接入 predicted trajectory 的 scene-space pipeline。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let meshAssetStore: MeshAssetStore
    private var pendingFrame: PendingSceneMetalFrame?

    init?(
        device: MTLDevice,
        assetCatalogResult: Result<MeshAssetCatalog, Error>
    ) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer / init(device:assetCatalogResult:)
// 修改后功能: SceneMetalRenderer 正式持有并初始化 TrajectoryPredictionPipeline，为主 scene pass 追加 predicted trajectory 编码做准备。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let trajectoryPredictionPipeline: TrajectoryPredictionPipeline
    private let meshAssetStore: MeshAssetStore
    private var pendingFrame: PendingSceneMetalFrame?

    init?(
        device: MTLDevice,
        assetCatalogResult: Result<MeshAssetCatalog, Error>
    ) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device),
              let trajectoryPredictionPipeline = TrajectoryPredictionPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        self.trajectoryPredictionPipeline = trajectoryPredictionPipeline
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }
}
```

这一步真实解决的是：

1. `SceneMetalRenderer` 现在已经能在自己的主 pass 编码过程中访问轨迹 pipeline。
2. `TrajectoryPredictionPipeline` 不需要再通过新的 overlay 体系接入，而是沿现有 scene renderer 扩展。
3. 初始化失败边界也同步扩大到 trajectory shader / depth state 是否可用。

## 2. `encodePendingFrame(...)`：放宽 3D scene 的进入条件

在修改前，`SceneMetalRenderer.encodePendingFrame(...)` 的 3D scene 分支条件是：

- 有 `renderFrameSnapshot`
- 有 `camera`
- `meshInstances` 非空

只有满足这三项才会走 3D scene；否则直接回退到 `triangle` fallback。这样一来，即便本帧只有 `predictedTrajectory` 而没有 mesh，scene pass 也不会被执行。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: encodePendingFrame(matching:into:)
// 修改前功能: 只有当 snapshot 同时拥有 camera 和 meshInstances 时才会进入 3D scene 编码；predictedTrajectory 尚不能触发 scene pass。
func encodePendingFrame(
    matching envelope: CombinedMetalFrameEnvelope,
    into encoder: MTLRenderCommandEncoder
) {
    // ... viewport / scissor 解析逻辑 ...

    if let renderFrameSnapshot = pendingFrame.renderFrameSnapshot,
       let camera = renderFrameSnapshot.camera,
       !renderFrameSnapshot.meshInstances.isEmpty {
        encodeMeshScene(
            renderFrameSnapshot: renderFrameSnapshot,
            camera: camera,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
        return
    }

    guard let triangle = pendingFrame.renderFrameSnapshot?.triangle else {
        return
    }

    trianglePipeline.encode(
        triangle: triangle,
        viewportRectPxTopLeft: clippedViewportRect,
        colorPixelFormat: envelope.colorPixelFormat,
        depthStencilPixelFormat: envelope.depthStencilPixelFormat,
        into: encoder
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: encodePendingFrame(matching:into:) / shouldEncodeScene(_:)
// 修改后功能: 3D scene 的进入条件改为“有 camera 且（有 meshInstances 或有 predictedTrajectory）”，同时保留 triangle fallback 的既有分支语义。
func encodePendingFrame(
    matching envelope: CombinedMetalFrameEnvelope,
    into encoder: MTLRenderCommandEncoder
) {
    // ... viewport / scissor 解析逻辑 ...

    let renderFrameSnapshot = pendingFrame.renderFrameSnapshot

    if let renderFrameSnapshot,
       let camera = renderFrameSnapshot.camera,
       shouldEncodeScene(renderFrameSnapshot) {
        encodeScene(
            renderFrameSnapshot: renderFrameSnapshot,
            camera: camera,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
        return
    }

    guard let triangle = renderFrameSnapshot?.triangle else {
        return
    }

    trianglePipeline.encode(
        triangle: triangle,
        viewportRectPxTopLeft: clippedViewportRect,
        colorPixelFormat: envelope.colorPixelFormat,
        depthStencilPixelFormat: envelope.depthStencilPixelFormat,
        into: encoder
    )
}

private func shouldEncodeScene(_ renderFrameSnapshot: RenderFrameSnapshot) -> Bool {
    !renderFrameSnapshot.meshInstances.isEmpty
        || renderFrameSnapshot.predictedTrajectory != nil
}
```

这里真实发生的变化是：

1. `predictedTrajectory != nil` 现在足以让 `SceneMetalRenderer` 进入 3D scene 分支。
2. `triangle` fallback 仍然保留，而且只有在没有可编码的 3D scene 内容时才会触发。
3. viewport / scissor / sceneViewport 的解析逻辑没有改，仍沿用 `.gameplay -> mainViewport`。

## 3. `encodeScene(...)`：在 mesh 编码后追加 trajectory 编码

在修改前，`SceneMetalRenderer` 只有 `encodeMeshScene(...)`，也就是 3D scene pass 实际上只能画 mesh asset。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: encodeMeshScene(...)
// 修改前功能: SceneMetalRenderer 的 3D scene pass 只会编码 meshInstances，不会消费 predictedTrajectory。
private func encodeMeshScene(
    renderFrameSnapshot: RenderFrameSnapshot,
    camera: RenderCamera3D,
    viewportRectPxTopLeft: CGRect,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    for meshInstance in renderFrameSnapshot.meshInstances {
        guard let meshAsset = meshAssetStore.asset(for: meshInstance.assetID) else {
            continue
        }

        meshPipeline.encode(
            meshAsset: meshAsset,
            meshInstance: meshInstance,
            camera: camera,
            viewportRectPxTopLeft: viewportRectPxTopLeft,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: encodeScene(...) / encodeMeshScene(...) / encodePredictedTrajectory(...)
// 修改后功能: SceneMetalRenderer 的主 scene pass 先编码 mesh，再追加 predicted trajectory，使轨迹复用同一 viewport 和同一主 pass 深度关系。
private func encodeScene(
    renderFrameSnapshot: RenderFrameSnapshot,
    camera: RenderCamera3D,
    viewportRectPxTopLeft: CGRect,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    if !renderFrameSnapshot.meshInstances.isEmpty {
        encodeMeshScene(
            renderFrameSnapshot: renderFrameSnapshot,
            camera: camera,
            viewportRectPxTopLeft: viewportRectPxTopLeft,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }

    if let predictedTrajectory = renderFrameSnapshot.predictedTrajectory {
        encodePredictedTrajectory(
            predictedTrajectory: predictedTrajectory,
            camera: camera,
            viewportRectPxTopLeft: viewportRectPxTopLeft,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
    }
}

private func encodePredictedTrajectory(
    predictedTrajectory: RenderPredictedTrajectorySnapshot,
    camera: RenderCamera3D,
    viewportRectPxTopLeft: CGRect,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    trajectoryPredictionPipeline.encode(
        predictedTrajectory: predictedTrajectory,
        camera: camera,
        viewportRectPxTopLeft: viewportRectPxTopLeft,
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat,
        into: encoder
    )
}
```

这一部分落下来的关键点是：

1. `predictedTrajectory` 现在正式作为 scene 内容参与主 pass，而不是被拆到 overlay 体系。
2. 轨迹编码顺序被明确放在 mesh 之后，这样它会自然使用当前 scene depth 关系。
3. `encodeMeshScene(...)` 仍然保留为独立 helper，只是被更高一层的 `encodeScene(...)` 调度。
4. 阶段5仍然没有修改平台层；scene 接线完全收敛在 `SceneMetalRenderer` 内部。

## 本阶段边界是否按计划收住

从当前实现看，阶段5的边界已经按计划落地：

1. 只修改了 `SceneMetalRenderer.swift`
2. 没有修改 `iOSViewController.swift`
3. 没有修改 `macOSViewController.swift`
4. 轨迹预测沿现有 scene renderer 生长，而不是拆去 overlay renderer 体系

## 验证结果

```bash
# 文件路径: 阶段5验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮修改文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 功能说明: 回归确认阶段5的 SceneMetalRenderer 接线已经被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段5没有破坏 macOS 目标的 scene 渲染编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 阶段5源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 只包含 `1` 个已跟踪文件修改。
- 生成本记录后，`commit_records/20260420_220806_stage5_scene_renderer_trajectory_integration.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
