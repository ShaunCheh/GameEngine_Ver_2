# 20260410_164821_stage4_render_path_logging

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal呈现链修复_46649272.plan.md` 的“阶段 4：验证与回归保护”实施后，本轮工作区中的代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及阶段 3 完成后的记录基线，但没有直接粘贴原始 `git diff`。
- 由于阶段 0 到阶段 3 的改动尚未提交，本文件中的“修改前”指的是“阶段 3 完成后的状态”，这样才能如实反映阶段 4 新增的变化。
- 本轮阶段 4 的实际代码改动只有 3 个文件：
- `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift`
- `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
- `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`
- 本轮没有改动计划中的“真机桌面直启验收步骤”本身；这里只补了最小定位日志，并完成了本机可执行的 lint / 双平台构建验证。

## 当前改动概览

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
# 功能说明: 下面是生成本记录前，与阶段 4 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
```

## 1. `MetalRenderer` 补“缓存帧 / 成功提交”日志点

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: renderFrame(_:), drawPendingFrame(to:)
// 修改前功能: renderer 已经能缓存快照并提交 drawable，但阶段 4 之前没有最小日志点来确认“缓存帧”和“成功 present”是否一一对应。
func renderFrame(_ context: RuntimeFrameContext) {
    guard let presentation = context.presentation,
          presentation.isVisible,
          let viewportLayout = context.viewportLayout,
          !viewportLayout.viewports.isEmpty else {
        pendingFrame = nil
        return
    }

    pendingFrame = PendingMetalFrame(
        frameIndex: context.frameIndex,
        presentation: presentation,
        viewportLayout: viewportLayout,
        renderFrameSnapshot: context.renderFrameSnapshot
    )

    drawScheduler?.requestDraw()
}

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

    // ... 后续 encode / present 流程 ...

    commandBuffer.present(renderTarget.drawable)
    commandBuffer.commit()
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift | 函数: renderFrame(_:), drawPendingFrame(to:), logCachedFrame(frameIndex:presentation:viewportCount:), logPresentedFrame(frameIndex:drawablePixelSize:viewportCount:), shouldLog(frameIndex:)
// 修改后功能: 在“缓存最新帧”和“成功 present”两个关键节点补最小日志，用于确认逻辑帧推进和 surface 提交是否稳定一一对应。
func renderFrame(_ context: RuntimeFrameContext) {
    guard let presentation = context.presentation,
          presentation.isVisible,
          let viewportLayout = context.viewportLayout,
          !viewportLayout.viewports.isEmpty else {
        pendingFrame = nil
        return
    }

    pendingFrame = PendingMetalFrame(
        frameIndex: context.frameIndex,
        presentation: presentation,
        viewportLayout: viewportLayout,
        renderFrameSnapshot: context.renderFrameSnapshot
    )

    logCachedFrame(
        frameIndex: context.frameIndex,
        presentation: presentation,
        viewportCount: viewportLayout.viewports.count
    )
    drawScheduler?.requestDraw()
}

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

    // ... 后续 encode / present 流程 ...

    commandBuffer.present(renderTarget.drawable)
    commandBuffer.commit()
    logPresentedFrame(
        frameIndex: pendingFrame.frameIndex,
        drawablePixelSize: drawablePixelSize,
        viewportCount: pendingFrame.viewportLayout.viewports.count
    )
}

private func logCachedFrame(
    frameIndex: UInt64,
    presentation: PresentationState,
    viewportCount: Int
) {
    guard shouldLog(frameIndex: frameIndex) else {
        return
    }

    let drawableSize = presentation.resolvedDrawablePixelSize
    let fields = [
        "kind=cachedFrame",
        "frame=\(frameIndex)",
        "visible=\(presentation.isVisible)",
        "viewportCount=\(viewportCount)",
        String(format: "drawablePixelSize=(%.1f,%.1f)", drawableSize.width, drawableSize.height)
    ]
    NSLog("[MetalRenderer] %@", fields.joined(separator: " "))
}

private func logPresentedFrame(
    frameIndex: UInt64,
    drawablePixelSize: CGSize,
    viewportCount: Int
) {
    guard shouldLog(frameIndex: frameIndex) else {
        return
    }

    let fields = [
        "kind=presentedFrame",
        "frame=\(frameIndex)",
        "viewportCount=\(viewportCount)",
        String(format: "drawablePixelSize=(%.1f,%.1f)", drawablePixelSize.width, drawablePixelSize.height)
    ]
    NSLog("[MetalRenderer] %@", fields.joined(separator: " "))
}

private func shouldLog(frameIndex: UInt64) -> Bool {
    frameIndex <= 5 || frameIndex.isMultiple(of: 120)
}
```

变更说明：

- `kind=cachedFrame` 对应“runtime 侧已经产出可绘制快照，并被 renderer 缓存”。
- `kind=presentedFrame` 对应“这一帧已经完成 encode 并成功 `present`”。
- 两端日志都做了节流：前 5 次必打，之后每 120 次打一次，避免持续旋转时日志爆炸。

## 2. `iOSGameView` 补“收到 draw request / 进入 draw(in:)”日志点

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: requestDraw(), draw(in:)
// 修改前功能: iOS 宿主已经有 drawable readiness 约束，但阶段 4 之前没有日志来确认 requestDraw 和 draw(in:) 是否真的按宿主生命周期稳定对应。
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
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: requestDraw(), draw(in:), logRenderEvent(kind:sequence:view:), shouldLog(sequence:)
// 修改后功能: iOS 宿主现在会在收到 draw request 和进入 draw(in:) 时分别打点，附带 visible / drawableReady / bounds / drawableSize 等关键信息。
private var drawRequestSequence: UInt64 = 0
private var drawEntrySequence: UInt64 = 0

func requestDraw() {
    drawRequestSequence += 1
    logRenderEvent(kind: "requestDraw", sequence: drawRequestSequence)
    guard isDrawableSurfaceReady else {
        return
    }

    setNeedsDisplay()
}

func draw(in view: MTKView) {
    drawEntrySequence += 1
    logRenderEvent(kind: "drawIn", sequence: drawEntrySequence, view: view)
    guard view === self,
          isDrawableSurfaceReady,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

private func logRenderEvent(kind: String, sequence: UInt64, view: MTKView? = nil) {
    guard shouldLog(sequence: sequence) else {
        return
    }

    let drawableSize = (view ?? self).drawableSize
    let fields = [
        "kind=\(kind)",
        "sequence=\(sequence)",
        "visible=\(isRenderingHostVisible)",
        "drawableReady=\(isDrawableSurfaceReady)",
        "window=\(window != nil)",
        String(format: "bounds=(%.1f,%.1f)", bounds.width, bounds.height),
        String(format: "drawableSize=(%.1f,%.1f)", drawableSize.width, drawableSize.height)
    ]
    NSLog("[iOSGameView] %@", fields.joined(separator: " "))
}

private func shouldLog(sequence: UInt64) -> Bool {
    sequence <= 5 || sequence.isMultiple(of: 120)
}
```

变更说明：

- `kind=requestDraw` 用来确认 runtime 每次请求绘制时，宿主当下是否 truly drawable-ready。
- `kind=drawIn` 用来确认 `setNeedsDisplay()` 之后是否真的进入了 `MTKView.draw(in:)`。
- 记录 `visible`、`drawableReady`、`window`、`bounds`、`drawableSize`，是为了后面定位 iOS 直启、home bar 过渡和 surface readiness 错位时有直接证据。

## 3. `macOSGameView` 同步补“收到 draw request / 进入 draw(in:)”日志点

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), draw(in:)
// 修改前功能: macOS 宿主已经只在 drawable surface ready 时申请和执行绘制，但阶段 4 前没有日志确认 requestDraw 与 draw(in:) 是否一一对应。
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
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: requestDraw(), draw(in:), logRenderEvent(kind:sequence:view:), shouldLog(sequence:)
// 修改后功能: macOS 宿主也在收到 draw request 和进入 draw(in:) 两端打点，便于对照鼠标经过局部重绘与真实 draw 提交之间是否仍存在错位。
private var drawRequestSequence: UInt64 = 0
private var drawEntrySequence: UInt64 = 0

func requestDraw() {
    drawRequestSequence += 1
    logRenderEvent(kind: "requestDraw", sequence: drawRequestSequence)
    guard isDrawableSurfaceReady else {
        return
    }

    needsDisplay = true
}

func draw(in view: MTKView) {
    drawEntrySequence += 1
    logRenderEvent(kind: "drawIn", sequence: drawEntrySequence, view: view)
    guard view === self,
          isDrawableSurfaceReady,
          let renderTarget = makeCurrentRenderTarget(for: view) else {
        return
    }

    metalFrameDrawer?.drawPendingFrame(to: renderTarget)
}

private func logRenderEvent(kind: String, sequence: UInt64, view: MTKView? = nil) {
    guard shouldLog(sequence: sequence) else {
        return
    }

    let drawableSize = (view ?? self).drawableSize
    let fields = [
        "kind=\(kind)",
        "sequence=\(sequence)",
        "visible=\(isRenderingHostVisible)",
        "drawableReady=\(isDrawableSurfaceReady)",
        "window=\(window != nil)",
        String(format: "bounds=(%.1f,%.1f)", bounds.width, bounds.height),
        String(format: "drawableSize=(%.1f,%.1f)", drawableSize.width, drawableSize.height)
    ]
    NSLog("[macOSGameView] %@", fields.joined(separator: " "))
}

private func shouldLog(sequence: UInt64) -> Bool {
    sequence <= 5 || sequence.isMultiple(of: 120)
}
```

变更说明：

- 这组日志和 iOS 侧保持同一形状，便于横向对比两平台的 request/draw 节奏。
- 如果 macOS 上后续仍出现“鼠标经过哪里哪里重绘”，现在可以直接对照 `requestDraw`、`drawIn` 和 `presentedFrame` 是否发生了错配。

## 4. 本轮验证结果

```bash
# 路径: 工作区验证 | 函数: ReadLints、xcodebuild
# 功能说明: 下面记录的是本轮阶段 4 改动完成后执行过的验证结果摘要。
ReadLints(paths: [
  "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift",
  "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
]) -> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
-> BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
-> BUILD SUCCEEDED
```

## 5. 本轮未在本地代跑的验收项

```bash
# 路径: 阶段4验收边界 | 函数: 不适用（说明性记录）
# 功能说明: 以下阶段 4 验收项需要在真实宿主环境中手工验证，本轮只完成了代码改动与本机构建验证。
- iOS 真机从桌面直启，不通过 Xcode。
- iOS home bar 上滑退出动画是否完整返回桌面。
- iOS 系统日志中是否不再出现 CAMetalLayerDrawable 重复 present / texture after present / IOGPU timeout 等报错。
- macOS 运行时三角形是否持续转动、鼠标经过窗口是否不再触发局部碎片重绘。
- 虚拟摇杆与按键是否仅影响输入语义，不再影响持续绘制。
```

## 6. 阶段 4 完成后的真实状态

- 代码层面已经具备计划里要求的四个关键日志节点：
- `MetalRenderer`：`cachedFrame`、`presentedFrame`
- `iOSGameView`：`requestDraw`、`drawIn`
- `macOSGameView`：`requestDraw`、`drawIn`
- 本轮没有继续改变渲染职责边界，只是在现有修复链上补定位证据。
- 接下来如果你在真机或 macOS 上复现问题，就可以直接对照 `GameRuntime`、`MetalRenderer`、`iOSGameView`、`macOSGameView` 四组日志看“逻辑帧推进”和“surface 提交”是否断链或错位。
