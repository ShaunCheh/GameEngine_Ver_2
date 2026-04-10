---
name: Metal三角形接入计划
overview: 基于当前 `Runtime + RenderSurface + FrameDriver` 边界，按 `presentation -> viewport -> renderer` 路线分阶段接入 Metal，最终在 iOS/macOS 上渲染并持续旋转一个三角形。
todos:
  - id: phase-0-boundaries
    content: 固定 PresentationState、ViewportLayout、RenderFrameSnapshot、MetalRenderer 四个核心边界
    status: pending
  - id: phase-1-mtkview-host
    content: 将 iOS/macOS GameView 升级为 MTKView 宿主并保持现有输入/生命周期行为
    status: pending
  - id: phase-2-presentation-state
    content: 扩展 RenderSurfaceSnapshot 为可支撑渲染的 PresentationState
    status: pending
  - id: phase-3-viewport-system
    content: 新增 ViewportPolicy、ViewportLayout、ViewportSystem 并接入 RuntimeFrameContext
    status: pending
  - id: phase-4-render-contract
    content: 为 EngineCore 补 RenderFrameSnapshot 输出契约并引入 TriangleDemoEngine
    status: pending
  - id: phase-5-metal-clear
    content: 实现 MetalRenderer 并先打通 clear pass 到 present 链路
    status: pending
  - id: phase-6-static-triangle
    content: 接入 shader、pipeline、顶点与 uniform，先绘制静态三角形
    status: pending
  - id: phase-7-rotating-triangle
    content: 把旋转状态闭环到 engine，并完成生命周期与 viewport 相关稳定化
    status: pending
isProject: false
---

# Metal 三角形接入计划

## 目标

- 在当前项目现有 `GameRuntime` 基础上接入 `Metal`。
- 不把渲染逻辑硬塞进 `GameView` 或 `MTKView` 回调，而是保持 `Runtime` 作为总调度边界。
- 最终在 iOS/macOS 上稳定实现“用 Metal 渲染一个旋转的三角形”。

## 核心决策

- 保持 [GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift) 的每帧顺序：`输入采样 -> engine.update -> frameRenderers`。
- 把 [GameEngine_Ver_2/Platform/iOS/iOSGameView.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSGameView.swift) 和 [GameEngine_Ver_2/Platform/macOS/macOSGameView.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/macOS/macOSGameView.swift) 升级为 `MTKView` 宿主，但继续承担输入宿主、焦点宿主、显示事实采样源职责。
- 把 [GameEngine_Ver_2/Runtime/RenderSurface.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RenderSurface.swift) 从轻量 `RenderSurfaceSnapshot` 提升为更完整的 `PresentationState` 语义，至少补齐 `surfacePixelSize` 和 `drawablePixelSize`。
- 新增 `ViewportSystem`。第一版即使只有单 viewport，也必须先补这层，避免布局、输入、渲染继续直接耦合在 surface 上。
- 旋转角度归属 engine 状态或 render snapshot；renderer 只负责把 snapshot 编码成 GPU 命令。
- 第一轮不拆 simulation/render 双时钟，不引入多线程渲染，继续沿用当前 [GameEngine_Ver_2/Runtime/FrameDriver.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/FrameDriver.swift) 闭环跑通完整链路。

## 架构主线

```mermaid
flowchart LR
    platformHost["平台宿主 PlatformHost"] --> presentation["显示事实 PresentationState"]
    presentation --> viewport["视口布局 ViewportLayout"]
    runtime["运行时 GameRuntime"] --> engine["引擎 EngineCore"]
    engine --> renderSnapshot["渲染快照 RenderFrameSnapshot"]
    presentation --> runtime
    viewport --> runtime
    runtime --> renderer["MetalRenderer"]
    renderSnapshot --> renderer
    renderer --> screen["屏幕输出 Drawable/Present"]
```



## 分阶段实施

### 阶段 0：边界定稿

- 目标：先把后续要新增的边界固定下来，避免重新退回“视图里直接画”的实现方式。
- 主要动作：明确 4 个核心对象：`PresentationState`、`ViewportLayout`、`RenderFrameSnapshot`、`MetalRenderer`。
- 主要动作：明确第一版只做单 viewport，不做分屏，不做材质系统，不做 scene graph。
- 主要动作：明确第一版 surface 宿主是 `MTKView`，不直接上 `CAMetalLayer` 手写封装。
- 涉及文件：[GameEngine_Ver_2/Runtime/RenderSurface.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RenderSurface.swift)、[GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift)、[GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift)。
- 阶段验收：所有后续改动都能明确落在 `presentation / viewport / render snapshot / renderer / platform host` 之一，不再散落进 `ViewController` 和 `GameView`。

### 阶段 1：把现有 GameView 升级成 Metal 宿主

- 目标：让平台 view 真正具备 `Metal` drawable 能力，同时不破坏已有输入链路。
- 主要动作：把 iOS/macOS 两侧 `GameView` 升级为 `MTKView` 子类。
- 主要动作：保留现有触摸、键盘、鼠标、焦点处理逻辑；macOS 侧仍由 [GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift) 绑定 host view。
- 主要动作：iOS 继续保留 [GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift) 对应的 overlay 叠层，不把 overlay 绘制塞进 Metal pass。
- 主要动作：工程层接入 `MetalKit`，并确保后续 `.metal` 文件进入 app target。
- 涉及文件：[GameEngine_Ver_2/Platform/iOS/iOSGameView.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSGameView.swift)、[GameEngine_Ver_2/Platform/macOS/macOSGameView.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/macOS/macOSGameView.swift)、[GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSViewController.swift)、[GameEngine_Ver_2/Platform/macOS/macOSViewController.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/macOS/macOSViewController.swift)、[GameEngine_Ver_2.xcodeproj/project.pbxproj](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2.xcodeproj/project.pbxproj)。
- 阶段验收：iOS/macOS 都能正常启动；输入、焦点、生命周期行为不回退；即使还未真正绘制三角形，也已经是一个真实的 `Metal` surface。

### 阶段 2：把 RenderSurfaceSnapshot 升级成可支撑渲染的显示事实

- 目标：补齐当前只有逻辑尺寸和 scale、缺少真实 drawable 尺寸真值的问题。
- 主要动作：扩充现有 `RenderSurfaceSnapshot`，或引入新名字 `PresentationState`，至少包含：`logicalSize`、`surfacePixelSize`、`drawablePixelSize`、`scale`、`safeAreaInsets`、`isVisible`。
- 主要动作：iOS/macOS 的 `GameView` 从 `MTKView.drawableSize` 采样真正 drawable 尺寸，作为 renderer 的最终尺寸真值。
- 主要动作：让 [GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift) 携带新的 presentation 状态，而不是只携带轻量 surface 快照。
- 主要动作：补日志，确保 resize、Retina scale、前后台切换时这些值是连续可信的。
- 涉及文件：[GameEngine_Ver_2/Runtime/RenderSurface.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RenderSurface.swift)、[GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift)、[GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift)、两个平台 `GameView`。
- 阶段验收：运行时每帧都能拿到完整显示事实；窗口尺寸变化和平台 scale 变化不再需要 renderer 自己猜。

### 阶段 3：补 ViewportSystem

- 目标：把“显示事实”翻译成“可渲染矩形”，补上当前缺失的中间层。
- 主要动作：新增 `ViewportPolicy`、`ViewportDescriptor`、`ViewportLayout`、`ViewportSystem.compute(...)`。
- 主要动作：第一版只支持 `.singleFullSurface`，让 `main viewport` 覆盖整个 drawable。
- 主要动作：统一约定 `ViewportLayout` 使用左上角原点的像素坐标，以便 UI、输入、safe area、虚拟控件共享同一套几何语义。
- 主要动作：让 `RuntimeFrameContext` 增加 `viewportLayout`，后续 renderer 和 UI 都从这里读，不再各自独立计算。
- 建议新增文件：[GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift)、[GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift)。
- 涉及文件：[GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift)、[GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift)。
- 阶段验收：窗口 resize 后，`viewportLayout` 能稳定更新；renderer 不再直接拿 `bounds` 或 `drawableSize` 自己决定画哪里。

### 阶段 4：给 engine 建立渲染输出契约

- 目标：解决当前 [GameEngine_Ver_2/Engine/EngineCore.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/EngineCore.swift) 只有 `update()`、没有 render output 的结构性缺口。
- 主要动作：新增一个兄弟协议，例如 `RenderableEngineCore`，让 `update()` 之后可以导出只读的 `RenderFrameSnapshot`。
- 主要动作：让 `GameRuntime` 在 `updateEngine(with:)` 之后拉取 render snapshot，再把它塞进 `RuntimeFrameContext` 交给 renderer。
- 主要动作：新增 demo engine，例如 `TriangleDemoEngine`，用于维护三角形角度、清屏色、基础几何参数。
- 主要动作：`RenderFrameSnapshot` 第一版只覆盖“一个清屏色 + 一个 triangle primitive + 一个 transform/uniform”，但结构要能自然扩展。
- 建议新增文件：[GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift)、[GameEngine_Ver_2/Engine/TriangleDemoEngine.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift)。
- 涉及文件：[GameEngine_Ver_2/Engine/EngineCore.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/EngineCore.swift)、[GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift)。
- 阶段验收：renderer 只消费 render snapshot，不直接读输入，也不直接维护业务状态；旋转角度来自 engine，而不是 renderer 私有状态。

### 阶段 5：接入 MetalRenderer，先打通清屏链路

- 目标：在不引入三角形前，先证明 `GameRuntime -> MetalRenderer -> currentDrawable -> present` 这条链是通的。
- 主要动作：新增 `MetalRenderer : RuntimeFrameRenderer`，初始化 `MTLDevice`、`MTLCommandQueue` 和基础 pipeline 依赖。
- 主要动作：为两个平台 `GameView` 提供 renderer 访问 `currentRenderPassDescriptor` 和 `currentDrawable` 的入口。
- 主要动作：使用 `presentation.drawablePixelSize + viewportLayout` 设置 `MTLViewport` 和 scissor，即使第一版只有一个 viewport。
- 主要动作：先只做 clear pass，稳定 present，不急着画几何。
- 主要动作：处理 `drawable` 不可用、视图不可见、窗口切后台等空值路径，避免运行时崩溃。
- 建议新增文件：[GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift)、[GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/MetalContext.swift)。
- 涉及文件：[GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSViewController.swift)、[GameEngine_Ver_2/Platform/macOS/macOSViewController.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/macOS/macOSViewController.swift)。
- 阶段验收：iOS/macOS 都能看到稳定清屏色；resize、隐藏、切后台、恢复前台不崩；present 节奏仍由当前 `FrameDriver` 驱动。

### 阶段 6：画出静态三角形

- 目标：让第一批真实 GPU draw call 跑起来。
- 主要动作：新增 `.metal` shader 文件，提供最小 vertex/fragment shader。
- 主要动作：定义三角形顶点数据和 uniform 结构，创建 render pipeline state。
- 主要动作：先画一个静止、居中、可见的三角形，不上来就做动画。
- 主要动作：用简单 uniform 矩阵处理 aspect，避免窗口长宽变化后明显拉伸，不把这部分逻辑写死在 view 里。
- 建议新增文件：[GameEngine_Ver_2/Shaders/Triangle.metal](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Shaders/Triangle.metal)、[GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift)。
- 涉及文件：`RenderFrameSnapshot` 相关文件、`MetalRenderer` 相关文件。
- 阶段验收：iOS/macOS 都能稳定看到静态三角形；窗口 resize 后仍在正确区域内；没有闪烁或随机丢帧。

### 阶段 7：把旋转闭环到 engine，并做稳定化

- 目标：完成最终里程碑，“用 Metal 渲染一个旋转的三角形”。
- 主要动作：在 `TriangleDemoEngine.update(deltaTime:input:)` 中推进角度，render snapshot 导出当前旋转矩阵或 angle uniform。
- 主要动作：`MetalRenderer` 每帧把 angle 或 transform 写进 uniform buffer，再编码 draw call。
- 主要动作：验证 `pause/resume`、`focus lost/gained`、`window resize`、`Retina scale`、`iOS` 前后台等生命周期，不让旋转和 present 状态失步。
- 主要动作：把 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift) 对整块 surface 的直接依赖迁到 viewport 语义上，避免 future fixed aspect 或 letterbox 时 UI/输入错位。
- 涉及文件：[GameEngine_Ver_2/Engine/TriangleDemoEngine.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Engine/TriangleDemoEngine.swift)、[GameEngine_Ver_2/Runtime/GameRuntime.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/GameRuntime.swift)、[GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift)、[GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift)、`MetalRenderer` 相关文件。
- 阶段验收：三角形在 iOS/macOS 上都能平滑旋转；应用切后台恢复后继续正常；窗口变化时不拉伸错位；虚拟控件 overlay 仍能正确叠在 Metal surface 之上。

## 验收策略

- 当前工程只有 app target，没有 tests target，因此图形链路第一轮以手工 smoke test 为主。
- 最值得补自动化的是 `ViewportSystem.compute(...)`；等这层落地后，可单独加测试目标验证不同尺寸、scale、safe area 组合。
- 手工验证矩阵至少覆盖：`macOS` 启动、resize、失焦/回焦；`iOS` 前后台切换、安全区变化、overlay 叠层；两端都要验证 `drawablePixelSize` 是否随环境变化正确更新。

## 明确不要这样做

- 不要把三角形直接写进 `iOSGameView.draw(_:)` 或 `macOSGameView.draw(_:)`。
- 不要让 `MTKView` 的 delegate 回调直接驱动 `engine.update()`，否则会把 runtime 和 renderer 重新绑死。
- 不要让 renderer 直接读 `safeArea`、`bounds`、`window scale` 自己算布局；这些必须经过 `presentation -> viewport`。
- 不要让虚拟控件长期继续只依赖 surface；`viewport` 一旦落地，就要迁过去。

