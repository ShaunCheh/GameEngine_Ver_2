# 20260410_105211_stage0_display_boundaries

## 记录范围

- 本文件如实记录“实施阶段 0”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改只做“边界定稿”，目标是把 `PresentationState`、`ViewportLayout`、`RenderFrameSnapshot`、`MetalRenderer` 四个核心边界立起来。
- 这次修改没有接入 `MetalKit`，没有把 `GameView` 改成 `MTKView`，也没有开始真实 GPU 渲染。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Runtime/RenderSurface.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是生成本记录前，与阶段 0 代码修改直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/RenderSurface.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
```

## 1. 从 `RenderSurfaceSnapshot` 分离出 `PresentationState` 语义

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: 不适用（RenderSurfaceSnapshot, RenderSurfaceProviding）
// 修改前功能: 运行时只有轻量 surface 快照，没有独立的 presentation 语义，也没有 surface -> presentation 的适配桥。
struct RenderSurfaceSnapshot: Equatable {
    var logicalSize: CGSize = .zero
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }
}

@MainActor
protocol RenderSurfaceProviding: AnyObject {
    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: 不适用（PresentationState, resolvedDrawablePixelSize, presentationState）
// 修改后功能: 在保留旧 surface 快照的同时，新增更完整的 PresentationState，并提供从旧快照到新模型的适配入口。
struct PresentationState: Equatable {
    var logicalSize: CGSize = .zero
    var surfacePixelSize: CGSize = .zero
    var drawablePixelSize: CGSize?
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    init(renderSurfaceSnapshot snapshot: RenderSurfaceSnapshot) {
        logicalSize = snapshot.logicalSize
        surfacePixelSize = snapshot.pixelSize
        drawablePixelSize = snapshot.pixelSize
        scale = snapshot.scale
        safeAreaInsets = snapshot.safeAreaInsets
        isVisible = snapshot.isVisible
    }

    var resolvedDrawablePixelSize: CGSize {
        drawablePixelSize ?? surfacePixelSize
    }
}

extension RenderSurfaceSnapshot {
    var presentationState: PresentationState {
        PresentationState(renderSurfaceSnapshot: self)
    }
}
```

变更说明：

- `RenderSurfaceSnapshot` 没有被删除，现阶段仍然保留为平台侧最小快照来源。
- `PresentationState` 先把未来真正需要的显示事实边界立起来，避免后续把 `drawable` 尺寸、缩放、安全区继续散落在 renderer 里临时计算。
- `presentationState` 适配桥保证阶段 0 只是在现有结构上补边界，不会提前破坏当前运行时链路。

## 2. 在帧上下文中补齐 `presentation / viewport / render snapshot / renderer` 四个边界

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（RuntimeFrameContext, RuntimeFrameInputConsumer, RuntimeFrameRenderer）
// 修改前功能: 帧上下文只携带输入和 render surface，还没有 presentation、viewport、render snapshot 三层边界，也没有 MetalRenderer 占位实现。
struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var virtualControls: VirtualControlsState?
}

@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update, so future renderers can consume the latest frame state.
    func renderFrame(_ context: RuntimeFrameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（RuntimeFrameContext, singleFullSurface(for:), renderFrame(_:)）
// 修改后功能: 帧上下文显式挂上 presentation、viewport、render snapshot，并新增默认单全屏 viewport 和 MetalRenderer 占位骨架。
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

struct ViewportLayout: Equatable {
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]

    static func singleFullSurface(for presentation: PresentationState) -> ViewportLayout {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return ViewportLayout(
            presentationPixelSize: drawableSize,
            viewports: [
                ViewportDescriptor(
                    id: .main,
                    rectPxTopLeft: CGRect(origin: .zero, size: drawableSize)
                )
            ]
        )
    }
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}

@MainActor
final class MetalRenderer: RuntimeFrameRenderer {
    func renderFrame(_ context: RuntimeFrameContext) {
        let _ = context.presentation
        let _ = context.viewportLayout
        let _ = context.renderFrameSnapshot
    }
}
```

变更说明：

- `RuntimeFrameContext` 现在已经具备未来 `presentation -> viewport -> renderer` 链路所需的上下文字段。
- `ViewportLayout.singleFullSurface(for:)` 把“第一版只做单 viewport”这条阶段 0 决策落成了代码，而不是停留在计划描述。
- `RenderFrameSnapshot` 目前只放了最小的 clear color 和 triangle 占位数据，作用是先固定未来 engine 的渲染输出契约方向。
- `MetalRenderer` 目前是占位骨架，还没有接任何 `Metal` API；这一步的目的只是先给后续真实 renderer 一个明确落点。

## 3. `GameRuntime` 每帧开始时显式构造 `presentation` 和默认 `viewport`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), currentRenderSurfaceSnapshot()
// 修改前功能: 每帧只会把 renderSurface 直接塞进 RuntimeFrameContext，运行时本身不会显式生成 presentation 和 viewport 语义。
func onFrame(deltaTime: TimeInterval) {
    guard runState == .running else { return }

    frameIndex += 1
    lastDeltaTime = deltaTime

    let pendingEvents = inputQueue.drainPendingEvents()
    let rawInputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
    var frameContext = RuntimeFrameContext(
        frameIndex: frameIndex,
        deltaTime: deltaTime,
        rawInput: rawInputFrame,
        gameplayInput: rawInputFrame,
        renderSurface: currentRenderSurfaceSnapshot(),
        virtualControls: nil
    )

    dispatchFrameInputConsumers(&frameContext)
    updateEngine(with: frameContext)
    dispatchFrameRenderers(frameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), currentPresentationState(from:), currentViewportLayout(from:)
// 修改后功能: 每帧先从现有 renderSurface 推导 presentation，再生成默认单全屏 viewport，并把这些边界放进 RuntimeFrameContext。
func onFrame(deltaTime: TimeInterval) {
    guard runState == .running else { return }

    frameIndex += 1
    lastDeltaTime = deltaTime

    let pendingEvents = inputQueue.drainPendingEvents()
    let rawInputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
    let renderSurface = currentRenderSurfaceSnapshot()
    let presentation = currentPresentationState(from: renderSurface)
    let viewportLayout = currentViewportLayout(from: presentation)
    var frameContext = RuntimeFrameContext(
        frameIndex: frameIndex,
        deltaTime: deltaTime,
        rawInput: rawInputFrame,
        gameplayInput: rawInputFrame,
        renderSurface: renderSurface,
        presentation: presentation,
        viewportLayout: viewportLayout,
        renderFrameSnapshot: nil,
        virtualControls: nil
    )

    dispatchFrameInputConsumers(&frameContext)
    updateEngine(with: frameContext)
    dispatchFrameRenderers(frameContext)
}

private func currentPresentationState(from renderSurface: RenderSurfaceSnapshot?) -> PresentationState? {
    renderSurface?.presentationState
}

private func currentViewportLayout(from presentation: PresentationState?) -> ViewportLayout? {
    guard let presentation else {
        return nil
    }

    return .singleFullSurface(for: presentation)
}
```

变更说明：

- 运行时主循环顺序没有改，仍然是 `输入采样 -> engine.update -> frameRenderers`。
- 阶段 0 新加的逻辑是“在帧开始时显式生成边界语义”，而不是提前引入真实渲染行为。
- `currentPresentationState(from:)` 和 `currentViewportLayout(from:)` 把推导逻辑固定在 `GameRuntime`，避免后续由 `ViewController`、`GameView` 或 renderer 各自临时补算。

## 4. 阶段 0 落地后的真实边界状态

- 已经落地：
  - `PresentationState`
  - `ViewportLayout`
  - `RenderFrameSnapshot`
  - `MetalRenderer` 占位骨架
- 明确还没做：
  - 没有接入 `MetalKit`
  - 没有把 `iOSGameView` / `macOSGameView` 改成 `MTKView`
  - 没有接 `MTLDevice`、`MTLCommandQueue`、`currentDrawable`
  - 没有让 `EngineCore` 真正输出渲染快照

## 5. 本轮验证

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证阶段 0 的边界改动没有破坏当前 macOS app target 的编译。
xcodebuild succeeded
```

```bash
# 路径: 代码诊断 | 函数: ReadLints(RenderSurface.swift, RuntimeFramePipeline.swift, GameRuntime.swift)
# 功能说明: 检查本轮修改的 3 个 Swift 文件是否引入新的 IDE 诊断问题。
No linter errors found
```

## 结论

- 这次改动如实完成了阶段 0 的“边界定稿”，并且只落在 `Runtime` 相关边界层。
- 当前工程已经具备了后续接入 `MTKView`、`ViewportSystem`、`RenderFrameSnapshot` 正式产出和 `MetalRenderer` 真正实现的骨架。
- 现阶段代码仍然没有真正开始 `Metal` 渲染，这与阶段 0 的目标保持一致。
