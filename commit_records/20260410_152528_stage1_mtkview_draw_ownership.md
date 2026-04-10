# 20260410_152528_stage1_mtkview_draw_ownership

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal呈现链修复_46649272.plan.md` 的“阶段 1：让 `GameView` 成为唯一 drawable 生命周期入口”实施后，本轮工作区里的代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及上一份阶段 0 记录中这两个文件的“修改后状态”。
- 由于 `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift` 和 `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift` 在阶段 0 已经发生过改动且尚未提交，所以本文件中的“修改前”指的是“阶段 0 实施后的状态”，这样才能如实反映阶段 1 新增的变化，而不是回退到更早的仓库基线。
- 本阶段的目标是把 onscreen drawable 的合法消费入口彻底收口到 `MTKViewDelegate.draw(in:)`，并让 `requestDraw()` 退化为纯 redraw request。

## 当前改动概览

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
# 功能说明: 下面是生成本记录前，与阶段 1 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
```

## 1. `iOSGameView` 接管 `MTKViewDelegate`，把 drawable 获取移入 `draw(in:)`

### 1.1 `configureMetalSurface()` 改成显式 redraw-request 模式

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: configureMetalSurface()
// 修改前功能: iOSGameView 已经是“窄接口宿主”，但还没有成为 MTKViewDelegate，requestDraw() 内部仍会直接尝试取当前 render target。
final class iOSGameView: MTKView, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    // ... 其他属性省略 ...

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("iOSGameView requires a Metal device to host an MTKView surface")
        }

        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: configureMetalSurface()
// 修改后功能: iOSGameView 现在显式实现 MTKViewDelegate，并切到 setNeedsDisplay 驱动的宿主 redraw 模式。
final class iOSGameView: MTKView, MTKViewDelegate, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    // ... 其他属性省略 ...

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("iOSGameView requires a Metal device to host an MTKView surface")
        }

        delegate = self
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = true
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
    }
}
```

变更说明：

- `delegate = self` 让宿主视图本身接管 `MTKView` 的绘制回调。
- `enableSetNeedsDisplay = true` 与 `isPaused = true` 组合后，`MTKView` 不会自己持续 draw，而是等待宿主显式发起 redraw request。
- 这样一来，运行时每帧做的事情就变成“请求宿主绘制”，而不是“自己在任意时刻拿 drawable 并 present”。

### 1.2 `requestDraw()` 不再取 drawable，只发 redraw request

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: requestDraw(), makeCurrentRenderTarget()
// 修改前功能: requestDraw() 在宿主内部直接构造当前 render target，并立即调用 metalFrameDrawer 进入真正绘制。
func requestDraw() {
    guard window != nil,
          !isHidden,
          alpha > 0,
          bounds.width > 0,
          bounds.height > 0,
          let renderTarget = makeCurrentRenderTarget() else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

/// Returns a render target owned by the current host draw request.
/// Keep this helper private so runtime code cannot fetch drawables directly,
/// cache them across frames, or touch them again after `present`.
private func makeCurrentRenderTarget() -> MetalRenderTarget? {
    guard let currentDrawable, let currentRenderPassDescriptor else {
        return nil
    }

    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat
    )
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: requestDraw(), draw(in:), makeCurrentRenderTarget(for:)
// 修改后功能: requestDraw() 现在只触发 setNeedsDisplay()；真正的 drawable 获取与 drawPendingFrame(to:) 调用被收口到 draw(in:)。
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

func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    // Runtime samples the latest surface metrics on the next frame tick.
}

/// This is the only legal onscreen drawable consumption entry point.
/// Drawables and render pass descriptors must be acquired here so the host
/// view, not runtime code, owns `MTKView`'s presentation lifecycle.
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

/// Returns a render target owned by the current `draw(in:)` pass.
/// Keep this helper private and call it only from `draw(in:)` so no other
/// code can cache drawables across frames or touch them again after `present`.
private func makeCurrentRenderTarget(for view: MTKView) -> MetalRenderTarget? {
    guard let currentDrawable = view.currentDrawable,
          let currentRenderPassDescriptor = view.currentRenderPassDescriptor else {
        return nil
    }

    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat
    )
}
```

变更说明：

- `requestDraw()` 的职责被严格收窄成“申请下一次宿主绘制”，它不再代表“当前已经拿到 drawable”。
- `draw(in:)` 成为 iOS 端唯一合法的 onscreen drawable 消费入口。
- `makeCurrentRenderTarget(for:)` 的调用点被限制到 `draw(in:)` 内部，避免再次出现“在其他回调里越过 `MTKView` 生命周期直接取 drawable”的路径。

## 2. `macOSGameView` 同步切换到 `MTKViewDelegate.draw(in:)` 入口

### 2.1 `configureMetalSurface()` 改成显式 redraw-request 模式

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: configureMetalSurface()
// 修改前功能: macOSGameView 与 iOS 阶段 0 状态一致，还没有把 MTKViewDelegate 作为 drawable 生命周期的正式入口。
final class macOSGameView: MTKView, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    // ... 其他属性省略 ...

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("macOSGameView requires a Metal device to host an MTKView surface")
        }

        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
        clearColor = MTLClearColor(
            red: 0.11,
            green: 0.11,
            blue: 0.12,
            alpha: 1
        )
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: configureMetalSurface()
// 修改后功能: macOSGameView 也改为 MTKViewDelegate + enableSetNeedsDisplay 模式，和 iOS 保持同一套宿主语义。
final class macOSGameView: MTKView, MTKViewDelegate, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    // ... 其他属性省略 ...

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("macOSGameView requires a Metal device to host an MTKView surface")
        }

        delegate = self
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = true
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
        clearColor = MTLClearColor(
            red: 0.11,
            green: 0.11,
            blue: 0.12,
            alpha: 1
        )
    }
}
```

变更说明：

- 这一步让 macOS 宿主也进入“请求重绘，而不是立刻抓 drawable”的模式。
- 两个平台的 `GameView` 终于在“谁拥有 drawable 生命周期”这个问题上完全对齐。

### 2.2 `requestDraw()` 改为只置脏，真正 draw 交给 `draw(in:)`

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), makeCurrentRenderTarget()
// 修改前功能: macOS 端 requestDraw() 也会直接尝试读取当前 drawable 和 render pass descriptor。
func requestDraw() {
    guard window != nil,
          !isHidden,
          bounds.width > 0,
          bounds.height > 0,
          let renderTarget = makeCurrentRenderTarget() else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

/// Returns a render target owned by the current host draw request.
/// Keep this helper private so runtime code cannot fetch drawables directly,
/// cache them across frames, or touch them again after `present`.
private func makeCurrentRenderTarget() -> MetalRenderTarget? {
    guard let currentDrawable, let currentRenderPassDescriptor else {
        return nil
    }

    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat
    )
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), draw(in:), makeCurrentRenderTarget(for:)
// 修改后功能: macOS 端与 iOS 端一致，requestDraw() 只置 needsDisplay，真正的 drawable 获取被移入 draw(in:)。
func requestDraw() {
    guard window != nil,
          !isHidden,
          bounds.width > 0,
          bounds.height > 0 else {
        return
    }

    needsDisplay = true
}

func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    // Runtime samples the latest surface metrics on the next frame tick.
}

/// This is the only legal onscreen drawable consumption entry point.
/// Drawables and render pass descriptors must be acquired here so the host
/// view, not runtime code, owns `MTKView`'s presentation lifecycle.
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

/// Returns a render target owned by the current `draw(in:)` pass.
/// Keep this helper private and call it only from `draw(in:)` so no other
/// code can cache drawables across frames or touch them again after `present`.
private func makeCurrentRenderTarget(for view: MTKView) -> MetalRenderTarget? {
    guard let currentDrawable = view.currentDrawable,
          let currentRenderPassDescriptor = view.currentRenderPassDescriptor else {
        return nil
    }

    return MetalRenderTarget(
        renderPassDescriptor: currentRenderPassDescriptor,
        drawable: currentDrawable,
        colorPixelFormat: colorPixelFormat
    )
}
```

变更说明：

- `needsDisplay = true` 只是在 AppKit 层请求一次宿主 redraw，不再隐式承担真正绘制。
- `draw(in:)` 现在是 macOS 端唯一合法的 onscreen drawable 消费入口。
- 这正是为了解掉此前“鼠标经过哪里哪里被局部重绘、三角形碎片化”的错位链路。

## 3. 本阶段完成后的职责变化

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift 与 GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw()
// 修改前功能: requestDraw() 既是“调度入口”，又在宿主内部直接承担了“读取当前 drawable 并开始真正绘制”的职责。
// 结果: 虽然公开接口已经收窄，但 drawable 的实际获取点仍然不在 MTKView 的正式 draw 回调里。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift 与 GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), draw(in:)
// 修改后功能: requestDraw() 只负责请求 redraw；draw(in:) 才是唯一合法的 onscreen target 获取与 drawPendingFrame(to:) 调用入口。
// 结果: drawable 生命周期真正回到了 MTKViewDelegate 语义下，后续阶段 2/3 只需继续收紧装配与生命周期，不必再推翻这条入口设计。
```

变更说明：

- 阶段 0 解决的是“公开接口太宽”；阶段 1 解决的是“实际 drawable 获取点仍然错位”。
- 到这一步，`GameRuntime -> MetalRenderer.renderFrame(_:) -> GameView.requestDraw() -> MTKView.draw(in:) -> MetalRenderer.drawPendingFrame(to:)` 这条分层已经成立。

## 4. 本轮验证结果

```bash
# 路径: 工作区验证 | 函数: ReadLints、xcodebuild
# 功能说明: 下面记录的是本轮阶段 1 改动完成后执行过的验证结果摘要。
ReadLints(paths: [
  "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift",
  "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
]) -> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
-> BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
-> BUILD SUCCEEDED
```

## 5. 阶段 1 完成后的真实状态

- 两个平台的 `GameView` 都已经成为 `MTKViewDelegate`，并且在代码层面把 `currentDrawable/currentRenderPassDescriptor` 的获取收口到了 `draw(in:)`。
- `requestDraw()` 已经退化为纯 redraw request；它不再表示“当前已经拿到 drawable”，也不再直接启动 Metal encode/present。
- 阶段 1 还没有处理阶段 2 中“iOS 帧源与宿主语义进一步对齐”的问题，也还没有处理阶段 3 中“失焦 / 后台 / 零尺寸时不再保留旧 pending frame”的进一步收口。
