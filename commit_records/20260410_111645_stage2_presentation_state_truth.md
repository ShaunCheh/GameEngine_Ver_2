# 20260410_111645_stage2_presentation_state_truth

## 记录范围

- 本文件如实记录“实施阶段 2”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short -- ...`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是让 `presentation` 成为真正可信的显示事实来源，补齐 `surfacePixelSize`、`drawablePixelSize` 和可观察这些变化的 runtime 日志。
- 这次修改没有实现 `ViewportSystem`，没有接入真正的 `MetalRenderer` draw/present，也没有让 `EngineCore` 产出 `RenderFrameSnapshot`。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Runtime/RenderSurface.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
  - `GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/RenderSurface.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift" "GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift"
# 功能说明: 下面是生成本记录前，与阶段 2 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/RenderSurface.swift
 M GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift
```

## 1. `RenderSurfaceSnapshot` 升级为可表达真实 surface/drawable 的显示事实

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: pixelSize, init(renderSurfaceSnapshot:)
// 修改前功能: RenderSurfaceSnapshot 只有逻辑尺寸与 scale，pixelSize 只能依赖推导；PresentationState 也只能把 snapshot.pixelSize 同时当成 surface 与 drawable 的像素真值。
struct RenderSurfaceSnapshot: Equatable {
    var logicalSize: CGSize = .zero
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }
}

struct PresentationState: Equatable {
    init(renderSurfaceSnapshot snapshot: RenderSurfaceSnapshot) {
        logicalSize = snapshot.logicalSize
        surfacePixelSize = snapshot.pixelSize
        drawablePixelSize = snapshot.pixelSize
        scale = snapshot.scale
        safeAreaInsets = snapshot.safeAreaInsets
        isVisible = snapshot.isVisible
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RenderSurface.swift | 函数: pixelSize, resolvedDrawablePixelSize, init(renderSurfaceSnapshot:)
// 修改后功能: RenderSurfaceSnapshot 显式携带 surfacePixelSize 与 drawablePixelSize，PresentationState 直接消费这些真实值，避免 renderer 继续猜测像素尺寸。
struct RenderSurfaceSnapshot: Equatable {
    var logicalSize: CGSize = .zero
    var surfacePixelSize: CGSize = .zero
    var drawablePixelSize: CGSize?
    var scale: CGFloat = 1
    var safeAreaInsets: RuntimeInsets = .zero
    var isVisible = false

    var pixelSize: CGSize {
        if surfacePixelSize != .zero {
            return surfacePixelSize
        }

        return CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
    }

    var resolvedDrawablePixelSize: CGSize {
        if let drawablePixelSize, drawablePixelSize != .zero {
            return drawablePixelSize
        }

        return pixelSize
    }
}

struct PresentationState: Equatable {
    init(renderSurfaceSnapshot snapshot: RenderSurfaceSnapshot) {
        logicalSize = snapshot.logicalSize
        surfacePixelSize = snapshot.pixelSize
        drawablePixelSize = snapshot.drawablePixelSize
        scale = snapshot.scale
        safeAreaInsets = snapshot.safeAreaInsets
        isVisible = snapshot.isVisible
    }
}
```

变更说明：

- `surfacePixelSize` 和 `drawablePixelSize` 现在都是 `RenderSurfaceSnapshot` 的一等字段，而不是只存在于 `PresentationState` 里。
- `pixelSize` 变成“优先使用真实 `surfacePixelSize`，否则回退到 `logicalSize * scale`”的兼容逻辑，避免现有调用立刻失效。
- 新增 `resolvedDrawablePixelSize`，让后续 `ViewportLayout`、renderer 和日志都能统一拿到 drawable 的最终真值。
- `PresentationState` 不再把 `snapshot.pixelSize` 机械复制到 `drawablePixelSize`，而是显式接入 `snapshot.drawablePixelSize`。

## 2. 两侧 `GameView` 开始采样真实 `surfacePixelSize` 和 `drawableSize`

### 2.1 iOS `GameView`

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改前功能: iOS 宿主只把 logicalSize、scale、safeArea 和可见性塞进快照，没有把 MTKView 的真实 drawableSize 采样出来。
func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.screen.scale ?? contentScaleFactor, 1)
    let safeArea = safeAreaInsets

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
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
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: currentRenderSurfaceSnapshot(), normalizedDrawablePixelSize()
// 修改后功能: iOS 宿主在快照中同时写入 surfacePixelSize 与 drawablePixelSize，把 MTKView 的 drawableSize 纳入显示事实链路。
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

private func normalizedDrawablePixelSize() -> CGSize? {
    guard drawableSize.width > 0, drawableSize.height > 0 else {
        return nil
    }

    return drawableSize
}
```

### 2.2 macOS `GameView`

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: currentRenderSurfaceSnapshot()
// 修改前功能: macOS 宿主和 iOS 一样，只导出逻辑尺寸与 scale，运行时无法区分 surface 像素尺寸和 drawable 像素尺寸。
func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
    let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1, 1)
    let safeArea = safeAreaInsets

    return RenderSurfaceSnapshot(
        logicalSize: bounds.size,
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
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: currentRenderSurfaceSnapshot(), normalizedDrawablePixelSize()
// 修改后功能: macOS 宿主和 iOS 一样，开始显式采样 surfacePixelSize 与 drawablePixelSize，保证 runtime 获取的是 MTKView 的真实显示事实。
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

private func normalizedDrawablePixelSize() -> CGSize? {
    guard drawableSize.width > 0, drawableSize.height > 0 else {
        return nil
    }

    return drawableSize
}
```

变更说明：

- 两侧宿主都开始显式采样 `surfacePixelSize = bounds * scale`。
- 两侧宿主都新增 `normalizedDrawablePixelSize()`，把 `MTKView.drawableSize` 作为 `drawablePixelSize` 真值来源，并对零尺寸做了保护。
- 这样 runtime 不再需要“猜” drawable 尺寸，而是直接使用宿主层采样出的真实值。

## 3. `GameRuntime` 改为记录 `presentation` 真值，并在显示事实变化时主动打日志

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logLifecycle(...), logFrame(...), renderSurfaceSummary(_:)
// 修改前功能: runtime 日志仍然以 renderSurface 为摘要来源，只输出 pixelSize，不会因为 presentation 变化而主动输出一条 frame 日志。
private func logLifecycle(
    event: String,
    clearedPendingEvents: Int = 0,
    suppressedInputEvents: Int = 0,
    frameOverride: UInt64? = nil
) {
    // ...
    if let renderSurfaceSummary = renderSurfaceSummary(currentRenderSurfaceSnapshot()) {
        fields.append("surface={\\(renderSurfaceSummary)}")
    }
}

private func logFrame(
    deltaTime: TimeInterval,
    pendingEventCount: Int,
    inputFrame: InputFrame,
    virtualControls: VirtualControlsState?
) {
    guard hasInputChanges || frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }
    // ...
}

private func renderSurfaceSummary(_ snapshot: RenderSurfaceSnapshot?) -> String? {
    // ...
    return "logicalSize=... pixelSize=... scale=... safeArea=... visible=..."
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), logLifecycle(...), logFrame(...), presentationSummary(_:)
// 修改后功能: runtime 现在会追踪最近一次 presentation，生命周期和帧日志都改为输出 presentation 摘要，并在显示事实变化时主动打印 frame 日志。
private var lastLoggedPresentation: PresentationState?

func onFrame(deltaTime: TimeInterval) {
    // ...
    dispatchFrameInputConsumers(&frameContext)
    let presentationChanged = presentation != lastLoggedPresentation
    logFrame(
        deltaTime: deltaTime,
        pendingEventCount: pendingEvents.count,
        inputFrame: frameContext.rawInput,
        virtualControls: frameContext.virtualControls,
        presentation: frameContext.presentation,
        presentationChanged: presentationChanged
    )
    lastLoggedPresentation = presentation
    updateEngine(with: frameContext)
    dispatchFrameRenderers(frameContext)
}

private func logLifecycle(
    event: String,
    clearedPendingEvents: Int = 0,
    suppressedInputEvents: Int = 0,
    frameOverride: UInt64? = nil
) {
    // ...
    let renderSurface = currentRenderSurfaceSnapshot()
    if let presentationSummary = presentationSummary(currentPresentationState(from: renderSurface)) {
        fields.append("presentation={\\(presentationSummary)}")
    }
}

private func logFrame(
    deltaTime: TimeInterval,
    pendingEventCount: Int,
    inputFrame: InputFrame,
    virtualControls: VirtualControlsState?,
    presentation: PresentationState?,
    presentationChanged: Bool
) {
    guard hasInputChanges || presentationChanged || frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }
    // ...
    if let presentationSummary = presentationSummary(presentation) {
        fields.append("presentation={\\(presentationSummary)}")
    }
}

private func presentationSummary(_ presentation: PresentationState?) -> String? {
    // ...
    return "logicalSize=... surfacePixelSize=... drawablePixelSize=... scale=... safeArea=... visible=..."
}
```

变更说明：

- 新增 `lastLoggedPresentation`，用于判断当前帧的显示事实是否发生变化。
- `logFrame(...)` 的签名扩大到显式接收 `presentation` 和 `presentationChanged`，并把“显示事实变化”加入了日志触发条件。
- 生命周期日志与帧日志都从 `surface={...}` 切换为 `presentation={...}`。
- 摘要内容从原先的 `pixelSize` 升级为 `surfacePixelSize + drawablePixelSize` 两套值，便于后续判断 `MTKView` 的真实 drawable 行为。

## 4. `VirtualControlsRenderer` 的可见性判断切到 `presentation`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift | 函数: renderFrame(_:)
// 修改前功能: 虚拟控件 overlay 是否显示仍然依赖旧的 renderSurface 可见性字段。
func renderFrame(_ context: RuntimeFrameContext) {
    guard let overlayView else {
        return
    }

    if context.renderSurface?.isVisible == true {
        overlayView.state = context.virtualControls ?? .disabled
    } else {
        overlayView.state = .disabled
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift | 函数: renderFrame(_:)
// 修改后功能: 虚拟控件 overlay 的可见性判断切到 presentation，和新的显示事实主来源保持一致。
func renderFrame(_ context: RuntimeFrameContext) {
    guard let overlayView else {
        return
    }

    if context.presentation?.isVisible == true {
        overlayView.state = context.virtualControls ?? .disabled
    } else {
        overlayView.state = .disabled
    }
}
```

变更说明：

- 当前唯一一个消费“显示可见性”的渲染挂点，已经从旧 `renderSurface` 切换到新 `presentation`。
- `VirtualControlsSystem` 仍然使用 `context.renderSurface` 进行布局与输入过滤，这一步没有改；它会放到后续 `viewport` 语义迁移时再处理。

## 5. 与阶段 2 相关但本轮实际没有改动的部分

- `RuntimeFramePipeline.swift` 本轮没有新增字段，阶段 0 里已经提前把 `presentation` 放进了 `RuntimeFrameContext`。
- `ViewportLayout` 本轮没有升级为正式 `ViewportSystem`，仍然是阶段 0 留下的默认单全屏布局。
- `MetalRenderer` 仍然是空骨架，没有接入 `MTLDevice`、`MTLCommandQueue` 或任何 draw/present 逻辑。
- `EngineCore` 仍然没有开始导出 `RenderFrameSnapshot`。

## 6. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(RenderSurface.swift, GameRuntime.swift, iOSGameView.swift, macOSGameView.swift, VirtualControlsRenderer.swift)
# 功能说明: 检查阶段 2 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS app target 在接入真实 presentation 采样和新日志后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在接入真实 presentation 采样和新日志后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 2 的核心目标：让 `presentation` 从占位映射升级为真正可信的显示事实来源。
- `GameRuntime` 现在能够观察并记录 `logicalSize`、`surfacePixelSize`、`drawablePixelSize` 等真实显示信息变化。
- 这一步依然没有越界到 viewport 正式实现或 Metal 绘制实现，符合阶段 2 的范围约束。
