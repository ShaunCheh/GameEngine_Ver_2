# 20260410_113645_stage4_engine_render_contract

## 记录范围

- 本文件如实记录“实施阶段 4”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short -- ...`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是为 engine 建立正式的渲染输出契约，让 runtime 能在 `update()` 之后提取 `RenderFrameSnapshot`。
- 这次修改没有开始真正的 `MetalRenderer` 绘制，也没有接入 `currentDrawable -> present`。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Engine/EngineCore.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
- 新增文件：
  - `GameEngine_Ver_2/Engine/TriangleDemoEngine.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Engine/EngineCore.swift" "GameEngine_Ver_2/Engine/TriangleDemoEngine.swift" "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift" "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"
# 功能说明: 下面是生成本记录前，与阶段 4 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Engine/EngineCore.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
?? GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
```

## 1. `EngineCore` 补正式渲染输出契约

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: update(deltaTime:input:)
// 修改前功能: engine 只有 update 契约，没有 render snapshot 输出口，runtime 无法在 update 后统一获取可渲染结果。
@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: currentRenderFrameSnapshot()
// 修改后功能: 新增 RenderableEngineCore，要求 engine 在 update 之后能够导出当前帧的 RenderFrameSnapshot。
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

变更说明：

- `RenderableEngineCore` 是 `EngineCore` 的兄弟协议，不会强迫所有 engine 立刻支持渲染输出。
- 这样 runtime 可以按需向下转型，避免把 render snapshot 逻辑硬塞进所有 engine 实现。

## 2. `RenderFrameSnapshot` 从帧管线文件迁移为独立渲染模型

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（RenderClearColor, RenderTrianglePrimitive, RenderFrameSnapshot）
// 修改前功能: render snapshot 相关结构内联在 RuntimeFramePipeline.swift 中，渲染模型和帧管线职责混在一起。
struct RenderClearColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    static let black = RenderClearColor(red: 0, green: 0, blue: 0, alpha: 1)
}

struct RenderTriangleVertex: Equatable {
    var x: Float
    var y: Float
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var rotationRadians: Float

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ],
        rotationRadians: 0
    )
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift | 函数: 不适用（RenderTransform2D, RenderTrianglePrimitive, RenderFrameSnapshot）
// 修改后功能: 把 render snapshot 抽到独立渲染模型文件，并将三角形旋转从裸字段升级为 2D transform 结构，便于后续扩展。
struct RenderTransform2D: Equatable {
    var translationX: Float = 0
    var translationY: Float = 0
    var rotationRadians: Float = 0
    var scaleX: Float = 1
    var scaleY: Float = 1

    static let identity = RenderTransform2D()
}

struct RenderTrianglePrimitive: Equatable {
    var vertices: [RenderTriangleVertex]
    var transform: RenderTransform2D = .identity

    static let unitTriangle = RenderTrianglePrimitive(
        vertices: [
            RenderTriangleVertex(x: 0, y: 0.6),
            RenderTriangleVertex(x: -0.6, y: -0.6),
            RenderTriangleVertex(x: 0.6, y: -0.6)
        ]
    )
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var triangle: RenderTrianglePrimitive? = nil
}
```

变更说明：

- `RenderFrameSnapshot` 现在属于 `Runtime/Rendering/`，不再和 `RuntimeFrameContext` 混在一个文件里。
- `rotationRadians` 被包进 `RenderTransform2D`，后续如果要补平移、缩放或矩阵转换，不需要再推倒 triangle primitive 结构。
- `RuntimeFramePipeline.swift` 本轮删除了这些渲染模型定义，只保留 `RuntimeFrameContext` 和渲染/输入协议。

## 3. 新增 `TriangleDemoEngine`，由 engine 持有旋转状态

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 4 之前没有专门的 demo engine 来维护三角形渲染状态，平台宿主仍然只实例化 PlaceholderEngineCore。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: update(deltaTime:input:), currentRenderFrameSnapshot(), advanceAnimation(deltaTime:)
// 修改后功能: TriangleDemoEngine 在 engine 内部维护旋转角度，并在 update 后导出 clearColor + triangle + transform 的 RenderFrameSnapshot。
@MainActor
final class TriangleDemoEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    private let clearColor: RenderClearColor
    private let triangleVertices: [RenderTriangleVertex]
    private let angularVelocityRadiansPerSecond: Float
    private var rotationRadians: Float = 0

    func update(deltaTime: TimeInterval, input: InputFrame) {
        advanceAnimation(deltaTime: deltaTime)
    }

    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        advanceAnimation(deltaTime: deltaTime)
    }

    func currentRenderFrameSnapshot() -> RenderFrameSnapshot {
        RenderFrameSnapshot(
            clearColor: clearColor,
            triangle: RenderTrianglePrimitive(
                vertices: triangleVertices,
                transform: RenderTransform2D(rotationRadians: rotationRadians)
            )
        )
    }
}
```

变更说明：

- 旋转状态 `rotationRadians` 现在明确归 engine 持有，renderer 后续只负责消费 snapshot。
- `TriangleDemoEngine` 同时实现了 `RenderableEngineCore` 和 `VirtualControlsAwareEngineCore`，保证 iOS 侧已有虚拟控件语义链路不会因为切换 demo engine 而断掉。
- `advanceAnimation(deltaTime:)` 和 `normalizedAngle(_:)` 把旋转推进和角度归一化收口在 engine 内部。

## 4. `GameRuntime` 在 `update` 之后提取 render snapshot

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), updateEngine(with:)
// 修改前功能: runtime 会在每帧构造 RuntimeFrameContext 并执行 engine.update，但不会在 update 后再回收 render snapshot。
func onFrame(deltaTime: TimeInterval) {
    // ...
    dispatchFrameInputConsumers(&frameContext)
    logFrame(...)
    lastLoggedPresentation = presentation
    updateEngine(with: frameContext)
    dispatchFrameRenderers(frameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), currentRenderFrameSnapshot()
// 修改后功能: runtime 在 update 之后显式提取 render snapshot，并把结果塞回 RuntimeFrameContext 再交给后续 renderer。
func onFrame(deltaTime: TimeInterval) {
    // ...
    dispatchFrameInputConsumers(&frameContext)
    logFrame(...)
    lastLoggedPresentation = presentation
    updateEngine(with: frameContext)
    frameContext.renderFrameSnapshot = currentRenderFrameSnapshot()
    dispatchFrameRenderers(frameContext)
}

private func currentRenderFrameSnapshot() -> RenderFrameSnapshot? {
    (engine as? any RenderableEngineCore)?.currentRenderFrameSnapshot()
}
```

变更说明：

- `renderFrameSnapshot` 的产生时机已经固定为 `engine.update(...)` 之后，符合阶段 4 的 plan。
- runtime 本身不关心具体 snapshot 内容，只负责在 engine 支持 `RenderableEngineCore` 时提取它。
- 这样后续 `MetalRenderer` 就可以只读 `context.renderFrameSnapshot`，不用直接读 engine 状态。

## 5. 平台装配层切换到 `TriangleDemoEngine`

### 5.1 iOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义
// 修改前功能: iOS 宿主仍然注入 PlaceholderEngineCore，运行时不会产生真实 render snapshot。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义
// 修改后功能: iOS 宿主改为注入 TriangleDemoEngine，让 runtime 的真实运行路径开始产出 render snapshot。
final class iOSViewController: UIViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
}
```

### 5.2 macOS

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义
// 修改前功能: macOS 宿主同样仍然注入 PlaceholderEngineCore，运行时主链路没有实际 render snapshot 提供者。
final class macOSViewController: NSViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift | 函数: 属性定义
// 修改后功能: macOS 宿主改为注入 TriangleDemoEngine，使桌面侧运行时也开始走真实 render snapshot 链路。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
}
```

变更说明：

- 两个平台宿主都切到了 `TriangleDemoEngine`，所以这次新增的 render contract 不是停留在抽象层，而是已经接入实际运行路径。
- `VirtualControlsSystem`、`VirtualControlsRenderer`、`FrameDriver`、`GameView` 装配逻辑都没有因此被改写。

## 6. 与阶段 4 相关但本轮实际没有改动的部分

- `MetalRenderer` 仍然是空骨架，本轮没有实现真正的 GPU draw/present。
- `ViewportSystem`、`PresentationState`、`RenderSurfaceSnapshot` 本轮没有变化，继续沿用前几个阶段的实现。
- 本轮没有增加 shader 文件，也没有开始创建 `Metal` pipeline state；这些属于后续阶段。

## 7. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(RenderFrameSnapshot.swift, EngineCore.swift, TriangleDemoEngine.swift, GameRuntime.swift, iOSViewController.swift, macOSViewController.swift)
# 功能说明: 检查阶段 4 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS app target 在接入 render snapshot 契约和 TriangleDemoEngine 后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在接入 render snapshot 契约和 TriangleDemoEngine 后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 4 的核心目标：让 engine 在 `update()` 之后能够导出 `RenderFrameSnapshot`。
- `GameRuntime` 已经建立起 “`update -> extract render snapshot -> hand to renderer`” 的正式链路。
- 这一步还没有开始真正画三角形，但渲染数据的归属已经从“未来在 renderer 里临时维护”改成了“由 engine 正式产出”，为阶段 5 和阶段 6 铺平了边界。
