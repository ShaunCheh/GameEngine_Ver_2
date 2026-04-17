# 20260417_140754_stage0_racing_model_boundary_annotations

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 0：锁定边界与里程碑”实施后，本轮工作区里的实际代码改动。
- 文件名前缀时间戳 `20260417_140754` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、修改后的当前源码，以及本轮 `ReadLints` 检查结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“边界锁定 + 演化说明注释”这件事，没有进入 `LowPolyCar1.obj` 的导入实现，没有进入 mesh pipeline，没有进入 `CarPreviewEngine` 或 `RacingGameEngine` 的功能开发。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short -- "GameEngine_Ver_2/Engine/EngineCore.swift" ...
# 功能说明: 下面是生成本记录前，与阶段 0 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/EngineCore.swift
 M GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
```

```bash
# 文件路径: 工作区差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Engine/EngineCore.swift" ...
# 功能说明: 下面是本轮阶段 0 改动的文件级增量统计。
 GameEngine_Ver_2/Engine/EngineCore.swift                         | 9 +++++++++
 GameEngine_Ver_2/Engine/TriangleDemoEngine.swift                 | 4 ++++
 GameEngine_Ver_2/Platform/iOS/iOSGameView.swift                  | 4 +++-
 GameEngine_Ver_2/Platform/iOS/iOSViewController.swift            | 3 +++
 GameEngine_Ver_2/Platform/macOS/macOSGameView.swift              | 4 +++-
 GameEngine_Ver_2/Platform/macOS/macOSViewController.swift        | 3 +++
 GameEngine_Ver_2/Runtime/GameRuntime.swift                       | 3 +++
 .../Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift       | 7 ++++++-
 .../Runtime/Rendering/Metal/MetalCompositionContracts.swift      | 6 +++++-
 .../Runtime/Rendering/Metal/MetalHostContracts.swift             | 3 ++-
 .../Runtime/Rendering/Metal/SceneMetalRenderer.swift             | 8 ++++++++
 GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift     | 7 +++++++
 GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift              | 5 +++++
 13 files changed, 61 insertions(+), 5 deletions(-)
```

## 1. `EngineCore.swift`：把未来赛车逻辑继续收口在 engine 边界内

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/EngineCore.swift
// 函数/作用域: protocol EngineCore / protocol VirtualControlsAwareEngineCore / protocol RenderableEngineCore
// 修改前功能: 只有接口签名；类型边界存在，但没有说明未来完整赛车引擎仍应通过这些协议与 runtime / renderer 解耦。
@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}

@MainActor
protocol RenderableEngineCore: EngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/EngineCore.swift
// 函数/作用域: protocol EngineCore / protocol VirtualControlsAwareEngineCore / protocol RenderableEngineCore
// 修改后功能: 给 engine、语义输入入口、render snapshot 交付点补充阶段 0 设计注释，明确未来赛车逻辑仍需藏在 engine 后面。
@MainActor
/// Owns the mutable simulation state for the running game.
/// Stage 0 intentionally keeps all future racing logic behind this seam so
/// runtime and renderer code do not reach back into vehicle or race state.
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
/// Optional higher-level input entry point for platforms that expose virtual
/// controls. Racing-specific input semantics should still be resolved before
/// the renderer sees a frame snapshot.
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}

@MainActor
/// Produces an immutable render snapshot after `update(...)` has advanced the
/// simulation. `CarPreviewEngine` and the later `RacingGameEngine` should both
/// keep using this handoff so renderers never read mutable gameplay state.
protocol RenderableEngineCore: EngineCore {
    func currentRenderFrameSnapshot() -> RenderFrameSnapshot
}
```

变更说明：

- 本次没有改协议签名，没有引入新抽象层。
- 真实变化是把“未来完整赛车引擎也必须继续通过 `RenderableEngineCore` 交付不可变 snapshot”写进协议层，而不是只留在计划里。

## 2. `RuntimeFramePipeline.swift` + `GameRuntime.swift`：把 `simulation -> snapshot -> renderer` 顺序写死

### 2.1 `RuntimeFramePipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: struct RuntimeFrameContext / protocol RuntimeFrameRenderer
// 修改前功能: 有 `renderFrameSnapshot` 字段和 renderer 协议，但只表达“帧数据流转”，没有把完整赛车引擎的阶段演化写进边界说明。
struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update so renderers can consume the latest frame state.
    // Surface-backed renderers should treat this as a snapshot submission point,
    // not as permission to fetch drawables or present directly. Host views own
    // drawable lifetime and must start the real onscreen draw pass themselves.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: struct RuntimeFrameContext / protocol RuntimeFrameRenderer
// 修改后功能: 在运行时上下文与 renderer 协议上明确这是“引擎更新后生成不可变渲染快照，再由 renderer 消费”的正式主链。
struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    // Carries the immutable scene description generated after engine update.
    // Stage 0 keeps this minimal, then later stages grow it into the full car,
    // track, camera, and HUD-facing render snapshot for the racing engine.
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update so renderers can consume the latest frame state.
    // Surface-backed renderers should treat this as a snapshot submission point,
    // not as permission to fetch drawables or present directly. Host views own
    // drawable lifetime and must start the real onscreen draw pass themselves.
    // That rule stays in place when the scene evolves from a demo triangle to
    // a full racing world with cars, track geometry, HUD, and overlays.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

### 2.2 `GameRuntime.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: onFrame(deltaTime:)
// 修改前功能: 先 updateEngine，再写入 renderFrameSnapshot，再 dispatchFrameRenderers；顺序已经正确，但代码里没有显式说明它必须保持稳定。
        lastLoggedPresentation = presentation
        updateEngine(with: frameContext)
        frameContext.renderFrameSnapshot = currentRenderFrameSnapshot()
        dispatchFrameRenderers(frameContext)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: onFrame(deltaTime:)
// 修改后功能: 在 engine 更新和 renderer 分发之间补注释，明确未来赛车系统也必须继续走“先 simulation，后 immutable snapshot”的顺序。
        lastLoggedPresentation = presentation
        updateEngine(with: frameContext)
        // Preserve the simulation -> snapshot -> renderer handoff order.
        // Future racing systems still live behind the engine boundary, then
        // publish immutable render data here for the renderer chain to consume.
        frameContext.renderFrameSnapshot = currentRenderFrameSnapshot()
        dispatchFrameRenderers(frameContext)
```

变更说明：

- 这里没有改任何控制流，只是把“顺序不能乱”的约束写进了运行时主链。
- 这一步对后续 `CarPreviewEngine` / `RacingGameEngine` 很重要，因为 renderer 不应该回读可变赛车世界状态。

## 3. `RenderFrameSnapshot.swift`：明确当前 triangle 只是临时占位，不是最终场景契约

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderFrameSnapshot
// 修改前功能: 结构里只有 `clearColor` 和 `triangle`，但没有说明这只是 demo 阶段的数据形状。
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: struct RenderFrameSnapshot
// 修改后功能: 明确这里是 engine 向 renderer 交付不可变场景快照的边界，当前 triangle 只是阶段 0 的临时内容。
/// Immutable scene data handed from the engine to renderers after simulation
/// has completed for the frame. Stage 0 still carries only the triangle demo,
/// but this boundary is intentionally the place that later expands to camera,
/// car, track, and HUD-facing scene data for the full racing engine.
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    /// Temporary demo primitive used to validate the runtime-to-renderer seam.
    /// Future stages replace this with richer 3D scene content instead of
    /// growing `TriangleDemoEngine` into a permanent gameplay renderer.
    var triangle: RenderTrianglePrimitive? = nil
}
```

变更说明：

- 这一步没有增加新字段。
- 真正锁定的是语义：后面扩展 camera、meshInstances、HUD 相关渲染数据时，应该继续扩这里，而不是把渲染状态散落回 renderer 或 platform 层。

## 4. `MetalHostContracts.swift` + `MetalCompositionContracts.swift`：把单一上屏出口和 encode-only renderer 边界写清楚

### 4.1 `MetalHostContracts.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift
// 函数/作用域: protocol MetalFrameDrawing
// 修改前功能: 已经说明这是 host-owned render target 的单次提交入口，但没有把未来车模 / HUD / overlay 也必须继续走这条链写明。
/// Accepts a host-owned render target for a single onscreen submission.
/// Implementations must not cache the drawable or assume they can present it
/// more than once.
@MainActor
protocol MetalFrameDrawing: AnyObject {
    func drawPendingFrame(to renderTarget: MetalRenderTarget)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift
// 函数/作用域: protocol MetalFrameDrawing
// 修改后功能: 在单次上屏提交的宿主契约上补充阶段 0 设计意图，明确后续 scene / HUD / overlay 仍然必须汇总到这一个提交点。
/// Accepts a host-owned render target for a single onscreen submission.
/// Implementations must not cache the drawable or assume they can present it
/// more than once. Future car scene, HUD, and overlay passes must still funnel
/// through this single host-owned submission point.
@MainActor
protocol MetalFrameDrawing: AnyObject {
    func drawPendingFrame(to renderTarget: MetalRenderTarget)
}
```

### 4.2 `MetalCompositionContracts.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: struct CombinedMetalFrameEnvelope / protocol MetalComposableRenderer
// 修改前功能: 有 combined drawer 向 composable renderer 传递共享元数据的协议，但没有写明这条 seam 会继续承接 mesh、track、HUD。
/// Carries only the shared frame metadata that a higher-level combined drawer
/// can pass down after the host has created the real render target.
struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalComposableRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    /// Encodes the renderer's pending frame into an encoder owned by a combined
    /// drawer. Implementations must not fetch drawables, create their own
    /// command buffers, or call present.
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: struct CombinedMetalFrameEnvelope / protocol MetalComposableRenderer
// 修改后功能: 在组合层 envelope 和 composable renderer 协议上补充演化说明，固定“renderer 只 encode、不拿 drawable”的规则。
/// Carries only the shared frame metadata that a higher-level combined drawer
/// can pass down after the host has created the real render target.
/// Stage 0 freezes this seam so later mesh, track, and HUD work can expand the
/// scene data without leaking drawable ownership back into scene renderers.
struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalComposableRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    /// Encodes the renderer's pending frame into an encoder owned by a combined
    /// drawer. Implementations must not fetch drawables, create their own
    /// command buffers, or call present. That encode-only rule remains stable
    /// when `SceneMetalRenderer` later swaps from the triangle demo to mesh,
    /// track, and additional racing-scene content.
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    )
}
```

变更说明：

- 两个文件都没有改协议形状，只是把“单一 present”和“scene renderer 只 encode”的长期约束写死。
- 这一步直接对应计划里的“不能新增第二条 drawable 获取路径，也不能引入第二个 presenter”。

## 5. `SceneMetalRenderer.swift` + `CombinedMetalFrameDrawer.swift`：把 scene encode 和 combined present 的职责分层写清楚

### 5.1 `SceneMetalRenderer.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: final class SceneMetalRenderer / func encodePendingFrame(matching:into:)
// 修改前功能: 实现已经是“只缓存 pending frame、只 encode triangle”的形状，但类型注释还没有说明未来 mesh / track 路线和 `.mtl` fallback 约束。
@MainActor
final class SceneMetalRenderer: MetalComposableRenderer {
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
              let triangle = pendingFrame.renderFrameSnapshot?.triangle else {
            return
        }
        // ... 当前只编码 triangle ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: final class SceneMetalRenderer / func encodePendingFrame(matching:into:)
// 修改后功能: 明确 SceneMetalRenderer 未来会从 triangle demo 演进到 mesh / track scene，但仍保持 pending-frame + encode-only 的职责边界。
@MainActor
/// Encodes scene content into the host-owned main pass without ever owning
/// drawables or presentation. Stage 0 keeps the implementation on the triangle
/// demo to lock the boundary; later stages replace the encode backend with a
/// mesh/track path while preserving the same pending-frame and encode-only seam.
/// When that happens, missing authored materials must fall back to engine
/// defaults so geometry visibility never depends on optional `.mtl` data.
final class SceneMetalRenderer: MetalComposableRenderer {
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        // Keep the actual scene data lookup here so future mesh rendering still
        // consumes only immutable frame snapshots plus asset-store state.
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex,
              let triangle = pendingFrame.renderFrameSnapshot?.triangle else {
            return
        }
        // ... 当前仍编码 triangle ...
    }
}
```

### 5.2 `CombinedMetalFrameDrawer.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: final class CombinedMetalFrameDrawer / func drawPendingFrame(to:)
// 修改前功能: 实现上已经是唯一的 combined drawer 和 `present` 出口，但类型注释还没有明确“未来所有附加 pass 也必须继续收口到这里”。
@MainActor
final class CombinedMetalFrameDrawer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh MetalRenderTarget that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one.
    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        // ... 创建 commandBuffer，编码 scene / overlay，然后 present ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: final class CombinedMetalFrameDrawer / func drawPendingFrame(to:)
// 修改后功能: 明确 CombinedMetalFrameDrawer 是唯一 host-facing submission 点，未来 mesh scene、HUD、overlay 追加 pass 也必须继续在这里统一提交。
@MainActor
/// Owns the only combined onscreen submission path for the host surface.
/// Future mesh scene, HUD, and overlay work may add more encoding here, but
/// they must still converge on this single command buffer / single present seam.
final class CombinedMetalFrameDrawer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    /// Encodes and presents exactly one host-provided drawable.
    /// The caller must pass a fresh MetalRenderTarget that belongs to the
    /// current host-managed draw pass; this method must never fetch its own
    /// drawable or reuse a previously presented one. Additional racing-engine
    /// passes should be scheduled inside this host-owned submission path rather
    /// than introducing a second presenter elsewhere in the stack.
    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        // ... 创建 commandBuffer，编码 scene / overlay，然后 present ...
    }
}
```

变更说明：

- 这里没有改任何 GPU 提交流程。
- 真实变化是：把 `SceneMetalRenderer` 与 `CombinedMetalFrameDrawer` 的长期边界在源码中显式写清楚，避免后续为了图省事把 mesh 加载、drawable 获取或 second presenter 塞回错误层级。

## 6. `macOSGameView.swift` + `iOSGameView.swift`：重申 `draw(in:)` 是唯一合法的 drawable 消费入口

### 6.1 `macOSGameView.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
// 函数/作用域: func draw(in:)
// 修改前功能: 已经说明 `draw(in:)` 是唯一合法的 onscreen drawable 消费入口，但没有把未来车模 / 赛道 / HUD 仍需走同一路径补充进去。
    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle.
    func draw(in view: MTKView) {
        // ... 宿主在这里创建当前 renderTarget 并交给 drawer ...
    }
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
// 函数/作用域: func draw(in:)
// 修改后功能: 在 host-owned draw callback 上补充未来演化说明，明确车模、赛道和 HUD 仍需继续从这个 draw callback 进入上屏流程。
    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle. Future
    /// car preview, track, and HUD rendering must still enter through this
    /// host-owned draw callback instead of opening a second drawable path.
    func draw(in view: MTKView) {
        // ... 宿主在这里创建当前 renderTarget 并交给 drawer ...
    }
```

### 6.2 `iOSGameView.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
// 函数/作用域: func draw(in:)
// 修改前功能: 已经说明 `draw(in:)` 是唯一合法的 drawable 入口，但没有把未来 HUD / 虚拟手柄组合也必须继续汇入这里写出来。
    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle.
    func draw(in view: MTKView) {
        // ... 宿主在这里创建当前 renderTarget 并交给 drawer ...
    }
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
// 函数/作用域: func draw(in:)
// 修改后功能: 在 iOS host view 上补充未来演化说明，明确车模、赛道、HUD、虚拟手柄的 onscreen 组合仍然只能从这个回调进入。
    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle. Future
    /// car preview, track, HUD, and virtual-controls composition still need to
    /// converge on this host-owned draw callback.
    func draw(in view: MTKView) {
        // ... 宿主在这里创建当前 renderTarget 并交给 drawer ...
    }
```

变更说明：

- 两个平台的 host view 行为都没有改。
- 本阶段只是把“只能有一个 host-owned draw callback”这个规则从现有事实提升为明确约束。

## 7. `macOSViewController.swift` + `iOSViewController.swift`：说明阶段 0 的平台优先级和装配职责

### 7.1 `macOSViewController.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: final class macOSViewController
// 修改前功能: 控制器只体现当前装配关系，没有说明它为什么是车模首个里程碑的验证路径。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .singleFullSurface
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: final class macOSViewController
// 修改后功能: 明确 macOS 单视口装配是首个车模里程碑的验证路径，控制器只负责 wiring，不承载赛车玩法逻辑。
/// The macOS single-surface assembly is the first validation path for the
/// upcoming car-model milestone. Keep this controller focused on wiring the
/// runtime, host view, and renderer chain rather than growing gameplay logic.
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .singleFullSurface
    )
}
```

### 7.2 `iOSViewController.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: final class iOSViewController
// 修改前功能: 控制器体现了 split viewport + virtual controls 的当前装配，但没有说明为什么阶段 0 不把车模首个里程碑压在这里。
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private let engineCore = TriangleDemoEngine()
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: final class iOSViewController
// 修改后功能: 明确 iOS 继续复用同一 runtime + Metal 提交主链，但车模首个里程碑优先落在 macOS 单视口路径。
/// iOS reuses the same runtime and Metal submission chain while also hosting
/// virtual controls. The first car-model milestone lands on the macOS
/// single-surface path before this split-viewport assembly adopts it.
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private let engineCore = TriangleDemoEngine()
}
```

变更说明：

- 这两个控制器的装配逻辑没有改。
- 实际写进去的是阶段 0 的平台策略：先 macOS 单视口验证，再让 iOS 复用同一条 scene / drawer 主链。

## 8. `TriangleDemoEngine.swift`：重新说明它只是边界验证参考，不是未来正式赛车引擎

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
// 函数/作用域: final class TriangleDemoEngine
// 修改前功能: 当前 demo engine 直接实现 `RenderableEngineCore`，但没有说明它在后续赛车引擎演化中的定位。
@MainActor
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let triangleColor: RenderTriangleColor
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
// 函数/作用域: final class TriangleDemoEngine
// 修改后功能: 明确 TriangleDemoEngine 只是当前 runtime-to-renderer 边界的已知正常参考实现，后续车模预览和完整赛车玩法要换成专用 engine。
@MainActor
/// Temporary demo engine that proves the runtime-to-renderer handoff.
/// Stage 0 keeps it around as a known-good reference, but future car preview
/// and full racing gameplay should move into dedicated engines that still
/// publish their scene data through `RenderableEngineCore`.
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let triangleColor: RenderTriangleColor
}
```

变更说明：

- 这里没有动 `update(...)` 和 `currentRenderFrameSnapshot()` 的行为。
- 它仍然是当前稳定参考实现，但源码里已经明确写出：后续不要把正式赛车逻辑继续堆进这个 demo engine。

## 验证结果

- `ReadLints` 检查本轮涉及的 13 个文件：未发现新的 lint 错误。
- 本轮没有执行 `build`、没有执行运行时验证，因为阶段 0 的实际变更仅是边界说明与演化注释，不包含功能行为调整。
- 从当前 `git diff --stat -- ...` 看，本轮阶段 0 共涉及 13 个文件，全部为注释与边界说明层面的增量，没有新增渲染功能、没有新增资源加载逻辑、没有改变现有 `present` 路径。

## 本阶段明确没有做的事

- 没有实现 `LowPolyCar1.obj` 的构建期导入。
- 没有新增 `MeshRuntimeAsset`、`MeshAssetManifest`、`MeshAssetStore`。
- 没有把 `RenderFrameSnapshot` 升级为 camera + mesh instances。
- 没有把 `SceneMetalRenderer` 从 triangle encode 切到 mesh pipeline。
- 没有把 `TriangleDemoEngine` 替换为 `CarPreviewEngine`。

## 结论

- 这一轮阶段 0 改动的真实结果，是把计划里要求的“单一 `present`、host-owned drawable、engine 更新后再交付 immutable snapshot、macOS 单视口优先验证、`.mtl` 缺失时未来要默认材质兜底”等约束写进了实际代码。
- 本轮没有提前进入阶段 1 或阶段 2；因此它是一次“边界冻结与设计意图落地”的修改记录，而不是车模展示功能记录。
