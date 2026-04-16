# 20260416_181307_stage0_scheme3_renderer_boundaries

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 0：锁定边界与最终命名”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、新建文件的当前源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“方案三类型命名与文件边界收敛”，没有进入阶段 1 的组合契约抽取，也没有进入阶段 2 的场景 renderer 拆分。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 0 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
```

## 1. 新增 `CombinedMetalFrameDrawer.swift`，先固定最终的 host-facing drawer 名字

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；方案三最终的 host-facing drawer 类型名还没有在 Runtime/Rendering/Metal 下固定。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 不适用（类型别名定义）
// 修改后功能: 阶段 0 先固定最终的 drawer 文件名和调用名，但底层仍然复用现有 MetalRenderer 实现，行为不变。
// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Later stages replace this alias with
// a real combined drawer that orchestrates multiple Metal renderers.
typealias CombinedMetalFrameDrawer = MetalRenderer
```

变更说明：

- 这一步的目标不是实现真正的 `CombinedMetalFrameDrawer`，而是先把平台装配层未来要依赖的最终名字占住。
- 当前它只是 `MetalRenderer` 的 `typealias`，因此 `drawPendingFrame(to:)`、`renderFrame(_:)`、`present` 路径都没有变化。

## 2. 新增 `SceneMetalRenderer.swift`，预留场景 renderer 的最终归属点

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；方案三还没有为场景 renderer 建立单独的最终落点。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer 类型定义
// 修改后功能: 阶段 0 只占住场景 renderer 的文件归属与最终命名，真实缓存与编码逻辑留到后续阶段迁入。
import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again.
}
```

变更说明：

- 当前文件仍然是空骨架，不实现 `RuntimeFrameRenderer`，也没有接入任何运行时路径。
- 这样做的目的，是把未来场景缓存和 `TrianglePipeline` 编码的归属提前钉死。

## 3. 新增 `VirtualControlsMetalRenderer.swift`，预留手柄 renderer 的最终归属点

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；方案三还没有为虚拟手柄 renderer 建立单独的最终落点。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer 类型定义
// 修改后功能: 阶段 0 只占住虚拟手柄 renderer 的文件归属与最终命名，真实状态缓存与 Metal 编码逻辑留到后续阶段迁入。
import Foundation

@MainActor
final class VirtualControlsMetalRenderer {
    // Stage 0 reserves the final virtual-controls renderer ownership point so
    // later stages can move virtualControls caching and Metal overlay encoding
    // here without renaming files or platform assembly again.
}
```

变更说明：

- 这一步同样没有改运行时行为，只是把方案三需要的第二个独立 renderer 落点先固定下来。
- 当前虚拟手柄的 Metal 编码仍然发生在旧的 `MetalRenderer` 内部。

## 4. `iOSViewController.swift` 的装配引用切到最终命名，但行为保持不变

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改前功能: iOS 装配层直接依赖旧名字 MetalRenderer，并把它同时注册为 metalFrameDrawer 和 RuntimeFrameRenderer。
private lazy var metalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        metalRenderer.setVirtualControlsOverlayEnabled(virtualControlsRenderMode == .metal)
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改后功能: iOS 装配层开始改用最终的 CombinedMetalFrameDrawer 名称，但底层仍然通过 typealias 复用现有 MetalRenderer，行为不变。
private lazy var combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let combinedMetalFrameDrawer {
        combinedMetalFrameDrawer.setVirtualControlsOverlayEnabled(virtualControlsRenderMode == .metal)
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
}
```

变更说明：

- 这里改的是平台装配层的调用名字，不是底层渲染链实现。
- `setVirtualControlsOverlayEnabled(...)` 仍然在旧实现上工作，所以 `.metal` / `.uiView` 的现有切换行为没有变化。

## 5. `macOSViewController.swift` 同步切到最终命名，但行为保持不变

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改前功能: macOS 装配层直接依赖旧名字 MetalRenderer，并把它作为唯一的 metalFrameDrawer 与 RuntimeFrameRenderer。
private lazy var metalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let metalRenderer {
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
    frameDriver.attach(to: gameView)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性装配 + loadView()
// 修改后功能: macOS 装配层也改用最终的 CombinedMetalFrameDrawer 名称，但仍然通过 typealias 复用现有 MetalRenderer 实现。
private lazy var combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
    deviceProvider: gameView,
    drawScheduler: gameView
)

override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    if let combinedMetalFrameDrawer {
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
    frameDriver.attach(to: gameView)
}
```

变更说明：

- 这一步确保 iOS / macOS 两个平台的 host-facing 命名先统一收敛到方案三目标结构。
- 当前 macOS 路径仍然只有旧的 `MetalRenderer` 在真正处理场景缓存和上屏。

## 6. `MetalRenderer.swift` 明确当前仍是阶段 0 过渡期的 combined implementation

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: MetalRenderer 类型定义
// 修改前功能: 文件里只有现有 combined implementation，没有明确声明它在方案三阶段 0 中的过渡身份。
@MainActor
final class MetalRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: MetalRenderer 类型定义
// 修改后功能: 补充阶段 0 注释，明确当前仍保留旧的 combined implementation，后续阶段再做真正的 renderer 拆分。
@MainActor
// Stage 0 keeps the existing combined implementation in place so platform
// assembly can switch to the final host-facing drawer name before the real
// renderer split lands in later stages.
final class MetalRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
```

变更说明：

- 这里没有改 `PendingMetalFrame`、`renderFrame(_:)`、`drawPendingFrame(to:)` 或任何 GPU 编码逻辑。
- 这条注释是对阶段 0 真实边界的显式声明：先改宿主装配命名，后改内部职责拆分。

## 7. `TrianglePipeline.swift` 与 `VirtualControlsMetalPipeline.swift` 的 helper 边界被显式固定

### 7.1 `TrianglePipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: TrianglePipeline 类型定义
// 修改前功能: 该文件只体现当前三角形 GPU pipeline 的实现，没有显式声明它在方案三中的 helper 边界。
@MainActor
final class TrianglePipeline {
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: TrianglePipeline 类型定义
// 修改后功能: 补充阶段 0 注释，明确 TrianglePipeline 继续只负责场景 GPU helper 角色，renderer 组合发生在它上层。
@MainActor
// Stage 0 fixes this file as the scene GPU helper ownership point. Renderer
// composition changes happen above this layer in later scheme-3 stages.
final class TrianglePipeline {
```

### 7.2 `VirtualControlsMetalPipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: VirtualControlsMetalPipeline 类型定义
// 修改前功能: 该文件承载当前虚拟手柄 Metal 编码实现，但没有显式声明它在方案三中的 helper 边界。
@MainActor
final class VirtualControlsMetalPipeline {
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: VirtualControlsMetalPipeline 类型定义
// 修改后功能: 补充阶段 0 注释，明确它继续只做虚拟手柄 GPU helper，renderer 组合拆分留到更上层的后续阶段。
@MainActor
// Stage 0 fixes this file as the virtual-controls GPU helper ownership point.
// Renderer composition stays above this layer until the dedicated renderer is
// extracted in later stages.
final class VirtualControlsMetalPipeline {
```

变更说明：

- 这两处都只是边界注释，不涉及 pipeline state、shader、uniform、blend、encode 逻辑的改动。
- 这样后续阶段就能在不重命名 helper 文件的前提下，把 renderer 组合层从 `MetalRenderer` 里逐步外提。

## 8. 本轮没有进入的内容

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/
// 函数/作用域: 方案三后续阶段范围说明
// 说明: 本轮没有新增 MetalCompositionContracts.swift。
// 说明: 本轮没有让 SceneMetalRenderer / VirtualControlsMetalRenderer 实现 RuntimeFrameRenderer。
// 说明: 本轮没有修改 RuntimeFrameContext、ViewportPolicy、ViewportSystem。
// 说明: 本轮没有引入第二个会 present 的 Metal presenter。
```

说明：

- 这条记录很关键，因为它说明当前阶段 0 仍然严格停留在“锁定最终名字和文件地图”。
- 也就是说，现在的运行时行为仍然是“旧 `MetalRenderer` 负责缓存、编码和 `present`”，并没有提前进入方案三真正的组合契约拆分。

## 结果总结

- `Runtime/Rendering/Metal` 下已经有了方案三的三个最终名字：
  - `CombinedMetalFrameDrawer`
  - `SceneMetalRenderer`
  - `VirtualControlsMetalRenderer`
- `iOSViewController` 和 `macOSViewController` 已经开始使用最终的 host-facing drawer 名称。
- `MetalRenderer` 仍然是当前真实的 combined implementation，只是被阶段 0 明确标成过渡实现。
- `TrianglePipeline` 和 `VirtualControlsMetalPipeline` 的 GPU helper 边界已显式固定，后续阶段不需要再改这两个文件的归属命名。

## 验证结果

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 0 改动后验证 iOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 0 改动后验证 macOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮新增文件和修改文件是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```
