# 20260410_161810_stage3_lifecycle_surface_readiness

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal呈现链修复_46649272.plan.md` 的“阶段 3：收口生命周期与可见性”实施后，本轮工作区中的代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及阶段 0 / 1 / 2 的已有记录文件，但没有直接粘贴原始 `git diff`。
- 由于阶段 0、1、2 的改动尚未提交，本文件中的“修改前”指的是“进入阶段 3 之前的最近一轮已实施状态”：
- `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift` 与 `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift` 的修改前，基于阶段 1 完成后的状态。
- `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift` 与 `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift` 的修改前，基于阶段 0 / 阶段 1 之后、阶段 3 之前的状态。
- `GameEngine_Ver_2/Runtime/GameRuntime.swift` 的修改前，基于阶段 2 完成前的状态，因为前两阶段没有改动该文件。
- 本阶段的目标是：失焦、暂停、停止、窗口消失、drawable surface 尚未就绪时，不再继续请求 draw，也不允许把旧的 pending frame 再次提交到新的 drawable。

## 当前改动概览

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
# 功能说明: 下面是生成本记录前，与阶段 3 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
```

## 1. `RuntimeFramePipeline` 新增 renderer 生命周期失效钩子

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameRenderer.renderFrame(_:)
// 修改前功能: runtime 只知道如何把帧快照交给 renderer，但没有一个正式入口去通知 renderer “之前缓存的帧已经因为生命周期变化而失效”。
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
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameRenderer.renderFrame(_:), RuntimeFrameRendererLifecycleAware.invalidatePendingFrame()
// 修改后功能: 在原有“提交帧快照”协议之外，再补一个专门用于生命周期失效时清空缓存帧的窄协议。
@MainActor
protocol RuntimeFrameRenderer: AnyObject {
    // Runs after engine update so renderers can consume the latest frame state.
    // Surface-backed renderers should treat this as a snapshot submission point,
    // not as permission to fetch drawables or present directly. Host views own
    // drawable lifetime and must start the real onscreen draw pass themselves.
    func renderFrame(_ context: RuntimeFrameContext)
}

@MainActor
protocol RuntimeFrameRendererLifecycleAware: AnyObject {
    // Called when runtime lifecycle or host-surface state makes any cached
    // frame invalid for future onscreen submission.
    func invalidatePendingFrame()
}
```

变更说明：

- 这一步没有把 `RuntimeFrameRenderer` 的主职责改大，而是额外补了一个“只负责生命周期失效”的窄接口。
- 这样 `GameRuntime` 可以在 pause/stop/focusLost 时清理 renderer 缓存，但仍然不需要知道 renderer 内部具体缓存了什么。

## 2. `GameRuntime` 在生命周期收口点主动废弃 renderer 的 pending frame

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: start(), stop(), onFocusLost(), setPaused(reason:lifecycleEvent:)
// 修改前功能: runtime 会 pause/stop frameDriver，也会清空输入队列，但不会主动通知 renderer 丢掉之前缓存的 pending frame。
func start() {
    guard runState == .stopped else { return }

    let clearedPendingEvents = clearInputState()
    frameIndex = 0
    lastDeltaTime = 0
    // ... 省略若干重置逻辑 ...
    runState = .running
    frameDriver.start()
}

func stop() {
    guard runState != .stopped else { return }

    let stoppedAtFrame = frameIndex
    let suppressedInputEvents = consumeSuppressedInputEventCount()
    frameDriver.stop()
    runState = .stopped
    // ... 后续只清输入和记录日志 ...
}

func onFocusLost() {
    guard focusState == .focused else { return }

    focusState = .unfocused
    if runState == .running {
        setPaused(reason: .focusLost, lifecycleEvent: "focusLost")
        return
    }

    let clearedPendingEvents = clearInputState()
    logLifecycle(event: "focusLost", clearedPendingEvents: clearedPendingEvents)
}

private func setPaused(reason: PauseReason, lifecycleEvent: String) {
    guard runState == .running else { return }

    let clearedPendingEvents = clearInputState()
    runState = .paused
    pauseReason = reason
    frameDriver.pause()
    logLifecycle(event: lifecycleEvent, clearedPendingEvents: clearedPendingEvents)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: start(), stop(), onFocusLost(), setPaused(reason:lifecycleEvent:), invalidateFrameRenderers()
// 修改后功能: runtime 在关键生命周期切换点显式通知 renderer 清空缓存帧，避免旧 pending frame 在新 drawable 上被错误重提。
func start() {
    guard runState == .stopped else { return }

    invalidateFrameRenderers()
    let clearedPendingEvents = clearInputState()
    frameIndex = 0
    lastDeltaTime = 0
    // ... 省略若干重置逻辑 ...
    runState = .running
    frameDriver.start()
}

func stop() {
    guard runState != .stopped else { return }

    let stoppedAtFrame = frameIndex
    let suppressedInputEvents = consumeSuppressedInputEventCount()
    frameDriver.stop()
    invalidateFrameRenderers()
    runState = .stopped
    // ... 后续继续清输入和记录日志 ...
}

func onFocusLost() {
    guard focusState == .focused else { return }

    focusState = .unfocused
    if runState == .running {
        setPaused(reason: .focusLost, lifecycleEvent: "focusLost")
        return
    }

    invalidateFrameRenderers()
    let clearedPendingEvents = clearInputState()
    logLifecycle(event: "focusLost", clearedPendingEvents: clearedPendingEvents)
}

private func setPaused(reason: PauseReason, lifecycleEvent: String) {
    guard runState == .running else { return }

    let clearedPendingEvents = clearInputState()
    runState = .paused
    pauseReason = reason
    frameDriver.pause()
    invalidateFrameRenderers()
    logLifecycle(event: lifecycleEvent, clearedPendingEvents: clearedPendingEvents)
}

private func invalidateFrameRenderers() {
    for renderer in frameRenderers {
        (renderer as? any RuntimeFrameRendererLifecycleAware)?.invalidatePendingFrame()
    }
}
```

变更说明：

- 这一步解决的是“runtime 虽然停了，但 renderer 里还留着旧帧”的问题。
- `start()` 里也做了一次失效通知，避免从旧运行周期遗留的缓存帧混进新一轮运行。
- `GameRuntime` 的主帧顺序没有被改动，仍然是“采样输入 -> 更新 engine -> 生成 render snapshot -> 分发给 renderers”。

## 3. `MetalRenderer` 把 pending frame 改成一次性消费，并按当前 drawable 的真实像素尺寸提交

### 3.1 增加生命周期失效能力

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: 类定义, renderFrame(_:), drawPendingFrame(to:)
// 修改前功能: renderer 会缓存 pendingFrame，但没有对外提供一个明确的“丢掉这张缓存帧”的生命周期入口。
import CoreGraphics
import Foundation
import Metal

@MainActor
final class MetalRenderer: RuntimeFrameRenderer, MetalFrameDrawing {
    private struct PendingMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private var pendingFrame: PendingMetalFrame?

    func renderFrame(_ context: RuntimeFrameContext) {
        // ... 缓存最新快照并 requestDraw() ...
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: 类定义, invalidatePendingFrame()
// 修改后功能: renderer 现在显式实现 RuntimeFrameRendererLifecycleAware，允许 runtime 在生命周期切换时主动废弃缓存帧。
import CoreGraphics
import Foundation
import Metal
import QuartzCore

@MainActor
final class MetalRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private struct PendingMetalFrame {
        var frameIndex: UInt64
        var presentation: PresentationState
        var viewportLayout: ViewportLayout
        var renderFrameSnapshot: RenderFrameSnapshot?
    }

    private var pendingFrame: PendingMetalFrame?

    func invalidatePendingFrame() {
        pendingFrame = nil
    }
}
```

变更说明：

- `import QuartzCore` 是这一轮真实新增的依赖，因为后面会读取 `CAMetalDrawable.texture` 的像素尺寸。
- `invalidatePendingFrame()` 让 renderer 能被 runtime 主动清空缓存，而不是只能被动等下一帧覆盖。

### 3.2 `drawPendingFrame(to:)` 改成“一次性消费 + 当前 drawable 像素真值校验”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: drawPendingFrame(to:)
// 修改前功能: 只要有 pendingFrame 就直接提交，viewport 裁剪使用的是 pendingFrame.presentation.resolvedDrawablePixelSize；提交后不会立刻清空缓存。
func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    guard let pendingFrame,
          let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
        return
    }

    let clearColor = pendingFrame.renderFrameSnapshot?.clearColor ?? .black
    let triangle = pendingFrame.renderFrameSnapshot?.triangle
    let drawablePixelSize = pendingFrame.presentation.resolvedDrawablePixelSize
    let renderPassDescriptor = renderTarget.renderPassDescriptor

    // ... 后续继续 encode / present ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: drawPendingFrame(to:), drawablePixelSize(from:), matchesDrawableSize(expected:actual:)
// 修改后功能: 正式提交前先把 pendingFrame 取出并清空；提交时使用当前 drawable.texture 的真实像素尺寸，若与缓存帧记录尺寸不符则直接丢弃。
func drawPendingFrame(to renderTarget: MetalRenderTarget) {
    guard let pendingFrame else {
        return
    }

    self.pendingFrame = nil

    guard let drawablePixelSize = drawablePixelSize(from: renderTarget),
          matchesDrawableSize(
              expected: pendingFrame.presentation.resolvedDrawablePixelSize,
              actual: drawablePixelSize
          ),
          let commandBuffer = metalContext.commandQueue.makeCommandBuffer() else {
        return
    }

    let clearColor = pendingFrame.renderFrameSnapshot?.clearColor ?? .black
    let triangle = pendingFrame.renderFrameSnapshot?.triangle
    let renderPassDescriptor = renderTarget.renderPassDescriptor

    // ... 后续 encode / present 逻辑保持原有流程，但 viewport 裁剪改用当前 drawable 的真实像素尺寸 ...
}

private func drawablePixelSize(from renderTarget: MetalRenderTarget) -> CGSize? {
    let texture = renderTarget.drawable.texture
    let drawablePixelSize = CGSize(
        width: CGFloat(texture.width),
        height: CGFloat(texture.height)
    )
    guard drawablePixelSize.width > 0, drawablePixelSize.height > 0 else {
        return nil
    }

    return drawablePixelSize
}

private func matchesDrawableSize(expected: CGSize, actual: CGSize) -> Bool {
    abs(expected.width - actual.width) < 0.5 && abs(expected.height - actual.height) < 0.5
}
```

变更说明：

- `self.pendingFrame = nil` 提前发生，意味着这张缓存帧只能消费一次，不能在下一次 `draw(in:)` 里继续被复用。
- 用当前 `drawable.texture` 的真实像素尺寸做校验，是为了避免“presentation 里记住的尺寸”和“真正提交时的 drawable 尺寸”短暂错位。
- 如果尺寸不一致，renderer 会直接放弃这张旧帧，等待 runtime 产生新的快照，而不是冒险把它提交到新 surface。

## 4. `iOSGameView` 只有在 drawable surface 就绪时才视为可绘制

### 4.1 视图脱离窗口时立即走失焦路径

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: didMoveToWindow()
// 修改前功能: 视图无论是进入窗口还是离开窗口，didMoveToWindow() 都只会尝试 activateInputFocus()。
override func didMoveToWindow() {
    super.didMoveToWindow()
    activateInputFocus()
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: didMoveToWindow()
// 修改后功能: 视图离开窗口时会立刻走 handleFocusLost()，避免窗口已失效但 runtime 还保持 focused。
override func didMoveToWindow() {
    super.didMoveToWindow()
    guard window != nil else {
        handleFocusLost()
        return
    }

    activateInputFocus()
}
```

### 4.2 `currentRenderSurfaceSnapshot()` / `requestDraw()` / `draw(in:)` 改为依赖 drawable readiness

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot(), requestDraw(), draw(in:)
// 修改前功能: surface 是否 visible 只看窗口/隐藏/alpha/尺寸；requestDraw() 和 draw(in:) 也只看这些条件，不要求 drawableSize 已经就绪。
func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.screen.scale ?? contentScaleFactor, 1)
    let safeArea = safeAreaInsets
    let surfacePixelSize = CGSize(
        width: bounds.width * scale,
        height: bounds.height * scale
    )

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
        surfacePixelSize: surfacePixelSize,
        drawablePixelSize: normalizedDrawablePixelSize(),
        scale: scale,
        safeAreaInsets: RuntimeInsets(
            top: safeArea.top,
            left: safeArea.left,
            bottom: safeArea.bottom,
            right: safeArea.right
        ),
        isVisible: window != nil && !isHidden && alpha > 0 && bounds.width > 0 && bounds.height > 0
    )
}

func requestDraw() {
    guard window != nil,
          !isHidden,
          alpha > 0,
          bounds.width > 0,
          bounds.height > 0 else {
        return
    }

    setNeedsDisplay()
}

func draw(in view: MTKView) {
    guard view === self,
          window != nil,
          !isHidden,
          alpha > 0,
          bounds.width > 0,
          bounds.height > 0,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot(), requestDraw(), draw(in:), isRenderingHostVisible, isDrawableSurfaceReady
// 修改后功能: iOS surface 只有在 drawableSize 已经有效时才被标记为 visible；requestDraw() / draw(in:) 都明确依赖 drawable surface readiness。
func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.screen.scale ?? contentScaleFactor, 1)
    let safeArea = safeAreaInsets
    let drawablePixelSize = normalizedDrawablePixelSize()
    let surfacePixelSize = CGSize(
        width: bounds.width * scale,
        height: bounds.height * scale
    )

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
        surfacePixelSize: surfacePixelSize,
        drawablePixelSize: drawablePixelSize,
        scale: scale,
        safeAreaInsets: RuntimeInsets(
            top: safeArea.top,
            left: safeArea.left,
            bottom: safeArea.bottom,
            right: safeArea.right
        ),
        isVisible: isRenderingHostVisible && drawablePixelSize != nil
    )
}

func requestDraw() {
    guard isDrawableSurfaceReady else {
        return
    }

    setNeedsDisplay()
}

func draw(in view: MTKView) {
    guard view === self,
          isDrawableSurfaceReady,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

private var isRenderingHostVisible: Bool {
    window != nil && !isHidden && alpha > 0 && bounds.width > 0 && bounds.height > 0
}

private var isDrawableSurfaceReady: Bool {
    isRenderingHostVisible && device != nil && normalizedDrawablePixelSize() != nil
}
```

变更说明：

- `isVisible` 现在不是单纯“窗口在不在”，而是“宿主可见并且 drawable surface 已经 ready”。
- 这一步直接缩小了“presentation 说自己可见，但真正 drawable 还没准备好”的错位窗口。
- `requestDraw()` 与 `draw(in:)` 共享同一条 readiness 判断，避免一边说能画、一边真正进 `draw(in:)` 又拿不到合法 surface。

## 5. `macOSGameView` 同步按 drawable readiness 收紧生命周期边界

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: viewDidMoveToWindow(), currentRenderSurfaceSnapshot(), requestDraw(), draw(in:)
// 修改前功能: macOS 端和 iOS 阶段 1 状态相同，窗口可见即可认为 surface visible，但不要求 drawableSize 已经 ready。
override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.acceptsMouseMovedEvents = true
    activateInputFocus()
}

func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1, 1)
    let safeArea = safeAreaInsets
    let surfacePixelSize = CGSize(
        width: bounds.width * scale,
        height: bounds.height * scale
    )

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
        surfacePixelSize: surfacePixelSize,
        drawablePixelSize: normalizedDrawablePixelSize(),
        scale: scale,
        safeAreaInsets: RuntimeInsets(
            top: safeArea.top,
            left: safeArea.left,
            bottom: safeArea.bottom,
            right: safeArea.right
        ),
        isVisible: window != nil && !isHidden && bounds.width > 0 && bounds.height > 0
    )
}

func requestDraw() {
    guard window != nil,
          !isHidden,
          bounds.width > 0,
          bounds.height > 0 else {
        return
    }

    needsDisplay = true
}

func draw(in view: MTKView) {
    guard view === self,
          window != nil,
          !isHidden,
          bounds.width > 0,
          bounds.height > 0,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: viewDidMoveToWindow(), currentRenderSurfaceSnapshot(), requestDraw(), draw(in:), isRenderingHostVisible, isDrawableSurfaceReady
// 修改后功能: macOS 端也只有在 drawable surface ready 时才视为可绘制，并在视图脱离窗口时立刻走失焦路径。
override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window != nil else {
        handleFocusLost()
        return
    }

    window?.acceptsMouseMovedEvents = true
    activateInputFocus()
}

func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1, 1)
    let safeArea = safeAreaInsets
    let drawablePixelSize = normalizedDrawablePixelSize()
    let surfacePixelSize = CGSize(
        width: bounds.width * scale,
        height: bounds.height * scale
    )

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
        surfacePixelSize: surfacePixelSize,
        drawablePixelSize: drawablePixelSize,
        scale: scale,
        safeAreaInsets: RuntimeInsets(
            top: safeArea.top,
            left: safeArea.left,
            bottom: safeArea.bottom,
            right: safeArea.right
        ),
        isVisible: isRenderingHostVisible && drawablePixelSize != nil
    )
}

func requestDraw() {
    guard isDrawableSurfaceReady else {
        return
    }

    needsDisplay = true
}

func draw(in view: MTKView) {
    guard view === self,
          isDrawableSurfaceReady,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

private var isRenderingHostVisible: Bool {
    window != nil && !isHidden && bounds.width > 0 && bounds.height > 0
}

private var isDrawableSurfaceReady: Bool {
    isRenderingHostVisible && device != nil && normalizedDrawablePixelSize() != nil
}
```

变更说明：

- macOS 端与 iOS 端现在共享同一套“窗口可见 + drawable ready 才能真正提交”的约束。
- 这一步正是为了避免窗口失效、脏区刷新或 resize 边界上继续复用旧 drawable。

## 6. 本轮验证结果

```bash
# 路径: 工作区验证 | 函数: ReadLints、xcodebuild
# 功能说明: 下面记录的是本轮阶段 3 改动完成后执行过的验证结果摘要。
ReadLints(paths: [
  "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift",
  "GameEngine_Ver_2/Runtime/GameRuntime.swift",
  "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift",
  "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
]) -> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
-> BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
-> BUILD SUCCEEDED
```

## 7. 本轮实施中的真实修正

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: 文件导入区, drawablePixelSize(from:)
// 功能说明: 本轮在读取 renderTarget.drawable.texture 后，编译器要求显式导入 QuartzCore；该问题已在同一轮实现中修正。
import CoreGraphics
import Foundation
import Metal
import QuartzCore

private func drawablePixelSize(from renderTarget: MetalRenderTarget) -> CGSize? {
    let texture = renderTarget.drawable.texture
    // ... 省略后续像素尺寸转换逻辑 ...
}
```

## 8. 阶段 3 完成后的真实状态

- runtime 现在会在关键生命周期切换点主动废弃 renderer 的缓存帧。
- `MetalRenderer` 的 pending frame 已经改成一次性消费，且提交时会核对当前 drawable 的真实像素尺寸。
- 两个平台的 `GameView` 只有在 drawable surface 真正 ready 时，才会把 surface 标记为 visible 并发起 draw request。
- 本轮没有改 `GameEngine_Ver_2/Runtime/RenderSurface.swift` 的 fallback 公式，而是先从宿主可见性与 drawable readiness 这一层把错位窗口收窄。
