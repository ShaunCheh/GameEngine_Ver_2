# 20260421_102516_stage2_virtual_controls_state_presentation_split

## 记录范围

- 本文件如实记录刚刚完成的“触控板策略化改造”阶段二源码修改，以及对应的验证结果。
- 文件名前缀时间戳 `20260421_102516` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 阶段二开始前，工作区为空；因此下面记录的 `git diff` / `git status` 可以直接视为本轮阶段二本身的源码增量。
- 记录内容参考了本轮阶段二开始前的 `git status --short`、当前 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `11` 个文件：
  - 已跟踪修改：`GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
  - 新增未跟踪：`GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift`
- 本轮没有修改任何既有 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（阶段二实施前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 确认阶段二开工前工作树为空，因此当前源码 changes 可以直接视为本轮阶段二的真实增量。
# [无输出]
```

```bash
# 文件路径: 项目根目录（记录文件时间戳）
# 函数/命令: date +"%Y%m%d_%H%M%S"
# 功能说明: 获取本记录文件名与标题使用的实际时间戳。
20260421_102516
```

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录本轮“状态/表现拆分”修改在生成 markdown 记录前的真实工作树状态；当前共有 10 个已跟踪源码文件修改，外加 1 个新增源码文件。
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift
```

```bash
# 文件路径: 项目根目录（本轮源码差异统计）
# 函数/命令: git diff --stat
# 功能说明: 统计本轮已跟踪源码文件的差异规模；这里不会把 1 个新增未跟踪文件计入 diff stat，所以需要结合 git status 一起理解实际改动面。
 .../iOS/UIViewVirtualControlsOverlayView.swift     | 22 +++----
 .../iOS/UIViewVirtualControlsRenderer.swift        |  4 +-
 GameEngine_Ver_2/Runtime/GameRuntime.swift         | 22 +------
 .../SliderVirtualControlsDriver.swift              | 37 ++++++++++--
 .../VirtualControlsInputDriver.swift               |  1 +
 .../InputSemantics/VirtualControlsState.swift      | 68 +++++-----------------
 .../InputSemantics/VirtualControlsSystem.swift     |  2 +
 .../Metal/VirtualControlsMetalPipeline.swift       | 11 ++--
 .../Metal/VirtualControlsMetalRenderer.swift       | 10 +++-
 .../Runtime/RuntimeFramePipeline.swift             |  1 +
 10 files changed, 80 insertions(+), 98 deletions(-)
```

从当前 changes 看，这一轮不是开始实现 `touchpad` 的相对位移手势，而是先完成阶段二的结构性拆分：

1. 把 `VirtualControlsState` 从“输入状态 + 渲染细节混合体”瘦身成纯输入总线。
2. 新增 `VirtualControlsPresentation`，承接 slider 布局、thumb 位置和按钮表现。
3. 让 `VirtualControlsInputDriver` / `SliderVirtualControlsDriver` 一次返回 `state + presentation` 两份结果。
4. 让 `RuntimeFrameContext` / `VirtualControlsSystem` / `GameRuntime` 正式把 presentation 串入每帧管线。
5. 让 Metal / UIView 两条虚拟控件渲染路径都改为消费 `VirtualControlsPresentation`，不再直接依赖 `VirtualControlsState` 的渲染字段。

## 1. `VirtualControlsState.swift` 瘦身，`VirtualControlsPresentation.swift` 新增

修改前，`VirtualControlsState` 同时承担了两类职责：

- 给引擎提供轴值与活动标记。
- 给渲染层提供 `layout`、`buttons`、`thumbCenter` 等 slider 专属表现数据。

这导致输入合同和渲染合同绑在一起。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
// 函数/作用域: VirtualAxisSliderState / VirtualControlButtonState / VirtualControlsState
// 修改前功能: 输入状态直接携带 layout、button 状态和 thumbCenter，既服务引擎又服务渲染层。
struct VirtualAxisSliderState: Equatable {
    var kind: VirtualAxisKind
    var touchID: Int?
    var value: CGFloat = 0
    var thumbCenter: CGPoint = .zero
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct VirtualControlButtonState: Equatable {
    var kind: VirtualControlButtonKind
    var touchID: Int?
    var isPressed = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var layout: VirtualControlsLayout?
    var axes: [VirtualAxisKind: VirtualAxisSliderState] = [:]
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = [:]
    var consumedTouchIds: Set<Int> = []
}
```

修改后，输入状态和渲染表现被拆成了两套结构：

修改后（输入状态）：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
// 函数/作用域: VirtualAxisState / VirtualControlsState
// 修改后功能: VirtualControlsState 只保留输入语义需要的 mode、轴值、活动标记与 consumedTouchIds。
struct VirtualAxisState: Equatable {
    var kind: VirtualAxisKind
    var value: CGFloat = 0
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var mode: VirtualControlsInputMode = .sliders
    var axes: [VirtualAxisKind: VirtualAxisState] = [:]
    var consumedTouchIds: Set<Int> = []

    func axisState(for kind: VirtualAxisKind) -> VirtualAxisState {
        guard let axisState = axes[kind] else {
            return VirtualAxisState(kind: kind, value: kind.neutralValue)
        }
        return axisState
    }
}
```

修改后（渲染表现）：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift
// 函数/作用域: VirtualAxisSliderState / VirtualControlButtonState / SliderVirtualControlsPresentation / VirtualControlsPresentation
// 修改后功能: 新增专门的渲染表现快照，承接 slider 的 layout、thumbCenter 和 button 表现，不再让渲染层直接读取 VirtualControlsState。
struct VirtualAxisSliderState: Equatable {
    var kind: VirtualAxisKind
    var touchID: Int?
    var value: CGFloat = 0
    var thumbCenter: CGPoint = .zero
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct VirtualControlButtonState: Equatable {
    var kind: VirtualControlButtonKind
    var touchID: Int?
    var isPressed = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct SliderVirtualControlsPresentation: Equatable {
    var layout: VirtualControlsLayout
    var axes: [VirtualAxisKind: VirtualAxisSliderState] = [:]
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = [:]
}

enum VirtualControlsPresentation: Equatable {
    case hidden
    case sliders(SliderVirtualControlsPresentation)
}
```

这一步的真实语义变化是：

1. `VirtualControlsState` 不再持有 `layout`、`buttons`、`thumbCenter`。
2. slider 专属渲染细节迁入新增文件 `VirtualControlsPresentation.swift`。
3. 这为后续 `touchpad` 引入另一类 presentation 留出了正式承载点。

## 2. `VirtualControlsInputDriver.swift` 与 `SliderVirtualControlsDriver.swift`：一次返回 `state + presentation`

阶段一完成后，driver 只返回 `VirtualControlsState`。阶段二把 driver 合同升级成同时返回输入状态和渲染表现。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
// 函数/作用域: VirtualControlsFrameResult
// 修改前功能: driver 每帧只返回 VirtualControlsState，渲染层仍然需要直接依赖该状态里的 layout/buttons/thumbCenter。
struct VirtualControlsFrameResult {
    var state: VirtualControlsState
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
// 函数/作用域: VirtualControlsFrameResult / VirtualControlsInputDriver
// 修改后功能: driver 每帧同时返回 state 与 presentation，为输入和渲染提供两份独立快照。
struct VirtualControlsFrameResult {
    var state: VirtualControlsState
    var presentation: VirtualControlsPresentation
}

@MainActor
protocol VirtualControlsInputDriver: AnyObject {
    var mode: VirtualControlsInputMode { get }

    func processFrame(
        inputFrame: InputFrame,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        configuration: VirtualControlsSystem.Configuration
    ) -> VirtualControlsFrameResult?

    func reset()
}
```

对应地，`SliderVirtualControlsDriver` 也从“直接往 `VirtualControlsState` 塞渲染细节”改成“先构建 sliderPresentation，再投影出纯输入轴值”。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: processFrame(...)
// 修改前功能: 直接把 slider axis/button 结果写进 VirtualControlsState，使输入状态继续承担渲染职责。
let axisStates = buildAxisStates(...)
let buttonStates = buildButtonStates(...)

var state = VirtualControlsState.idle(layout: layout)
state.axes = axisStates
state.buttons = buttonStates
state.consumedTouchIds = consumedTouchIDs
return VirtualControlsFrameResult(state: state)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: processFrame(...) / inputAxisStates(from:)
// 修改后功能: slider driver 先构建 sliderPresentation，再把它投影成引擎需要的纯输入轴状态。
let sliderAxisStates = buildAxisStates(
    inputFrame: inputFrame,
    layout: layout,
    configuration: configuration,
    previousAxisTouchIDs: previousAxisTouchIDs,
    consumedTouchIDs: &consumedTouchIDs
)
let buttonStates = buildButtonStates(
    inputFrame: inputFrame,
    layout: layout,
    previousButtonTouchIDs: previousButtonTouchIDs,
    consumedTouchIDs: &consumedTouchIDs
)

var state = VirtualControlsState.idle(mode: mode)
state.axes = inputAxisStates(from: sliderAxisStates)
state.consumedTouchIds = consumedTouchIDs

let sliderPresentation = SliderVirtualControlsPresentation(
    layout: layout,
    axes: sliderAxisStates,
    buttons: buttonStates
)

return VirtualControlsFrameResult(
    state: state,
    presentation: .sliders(sliderPresentation)
)
```

这一步的真实变化是：

1. slider driver 继续保留旧的 slider 触摸计算逻辑，但不再把 `thumbCenter` / `buttons` 写回 `VirtualControlsState`。
2. 新增 `inputAxisStates(from:)`，把 slider 专属状态投影成纯输入 `VirtualAxisState`。
3. 后续 `TouchpadVirtualControlsDriver` 可以走同一套 `state + presentation` 合同，而不需要污染引擎输入结构。

## 3. `RuntimeFramePipeline.swift`、`VirtualControlsSystem.swift`、`GameRuntime.swift`：把 presentation 串进每帧管线

修改前，`RuntimeFrameContext` 里只有 `virtualControls`，`VirtualControlsSystem` 只往 context 写输入状态，`GameRuntime` 的日志汇总还会继续访问 `layout/buttons`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: RuntimeFrameContext
// 修改前功能: 帧上下文只携带 virtualControls，不存在独立的 presentation 通道。
struct RuntimeFrameContext {
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
    var raceOverlayActions: RaceOverlayActions = .none
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: processFrameInput(_:)
// 修改前功能: 协调器只把 driver 返回的 state 写回 context.virtualControls。
currentState = frameResult.state
context.virtualControls = frameResult.state
context.gameplayInput = filteredInputFrame(
    from: context.rawInput,
    excludingTouchIDs: frameResult.state.consumedTouchIds
)
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: virtualControlsSummary(_:)
// 修改前功能: 运行时日志仍然依赖 virtualControls.layout 与 virtualControls.buttons 来构造按钮摘要。
let buttonKinds = Set(
    (virtualControls.layout?.buttonLayouts.map(\\.kind) ?? [])
        + Array(virtualControls.buttons.keys)
)
let buttonSummary = buttonKinds
    .sorted(by: { $0.rawValue < $1.rawValue })
    .map { kind in
        let state = virtualControls.buttonState(for: kind)
        return "\\(kind.rawValue)(down=\\(state.isPressed) pressed=\\(state.pressedThisFrame) released=\\(state.releasedThisFrame))"
    }
    .joined(separator: ",")
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: RuntimeFrameContext
// 修改后功能: 帧上下文正式新增 virtualControlsPresentation，成为渲染层读取虚拟控件表现的唯一入口。
struct RuntimeFrameContext {
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
    var virtualControlsPresentation: VirtualControlsPresentation? = nil
    var raceOverlayActions: RaceOverlayActions = .none
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: processFrameInput(_:)
// 修改后功能: 协调器同时把输入状态和渲染表现写回 frame context；当 driver 不可用时，把 presentation 显式置为 .hidden。
if let frameResult = inputDriver.processFrame(
    inputFrame: context.rawInput,
    presentation: presentation,
    viewportLayout: viewportLayout,
    configuration: configuration
) {
    currentState = frameResult.state
    context.virtualControls = frameResult.state
    context.virtualControlsPresentation = frameResult.presentation
    context.gameplayInput = filteredInputFrame(
        from: context.rawInput,
        excludingTouchIDs: frameResult.state.consumedTouchIds
    )
} else {
    reset()
    context.virtualControls = .disabled
    context.virtualControlsPresentation = .hidden
    context.gameplayInput = context.rawInput
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: onFrame(deltaTime:) / hasVirtualControlsChanges(_:) / virtualControlsSummary(_:)
// 修改后功能: 运行时初始化 frameContext 时补上 virtualControlsPresentation；日志和变化判断不再依赖 buttons/layout，只基于 mode + axes。
var frameContext = RuntimeFrameContext(
    frameIndex: frameIndex,
    deltaTime: deltaTime,
    rawInput: rawInputFrame,
    gameplayInput: rawInputFrame,
    renderSurface: renderSurface,
    presentation: presentation,
    viewportLayout: viewportLayout,
    renderFrameSnapshot: nil,
    virtualControls: nil,
    virtualControlsPresentation: nil,
    raceOverlayActions: .none
)

private func hasVirtualControlsChanges(_ virtualControls: VirtualControlsState?) -> Bool {
    guard let virtualControls, virtualControls.isEnabled else {
        return false
    }

    return virtualControls.axes.values.contains(where: { axisState in
        axisState.isActive || axisState.pressedThisFrame || axisState.releasedThisFrame
    })
}

private func virtualControlsSummary(_ virtualControls: VirtualControlsState?) -> String? {
    // ...
    return "mode=\\(virtualControls.mode.rawValue) axes=[\\(axisSummary)] consumedTouchIds=[\\(consumedTouchIDs)]"
}
```

这里的关键变化不是多加了一个字段，而是正式把“presentation 是渲染层数据，不是引擎输入数据”落到了 runtime contract 上。

## 4. Metal / UIView 虚拟控件渲染路径都改为读 `VirtualControlsPresentation`

### 4.1 `VirtualControlsMetalPipeline.swift` 与 `VirtualControlsMetalRenderer.swift`

修改前，Metal 渲染器缓存的是 `VirtualControlsState`，pipeline 的 `encode(...)` 也直接读取 `virtualControls.layout` / `virtualControls.buttonState(...)`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: PendingVirtualControlsMetalFrame / renderFrame(_:) / encodePendingFrame(...)
// 修改前功能: Metal renderer 直接缓存 VirtualControlsState，并把它传给 pipeline。
private struct PendingVirtualControlsMetalFrame {
    var frameIndex: UInt64
    var virtualControls: VirtualControlsState
}

pendingFrame = PendingVirtualControlsMetalFrame(
    frameIndex: context.frameIndex,
    virtualControls: context.virtualControls ?? .disabled
)

virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: envelope.presentation,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: encode(...)
// 修改前功能: pipeline 直接从 VirtualControlsState 读取 layout、axisState 和 buttonState。
func encode(
    virtualControls: VirtualControlsState,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard virtualControls.isEnabled,
          let layout = virtualControls.layout,
          presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0,
          let viewport = fullSurfaceViewport(from: presentation),
          let scissorRect = fullSurfaceScissorRect(from: presentation) else {
        return
    }
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: PendingVirtualControlsMetalFrame / renderFrame(_:) / encodePendingFrame(...)
// 修改后功能: Metal renderer 缓存 VirtualControlsPresentation，并且仅在 .sliders 分支时把 SliderVirtualControlsPresentation 交给 pipeline。
private struct PendingVirtualControlsMetalFrame {
    var frameIndex: UInt64
    var presentation: VirtualControlsPresentation
}

pendingFrame = PendingVirtualControlsMetalFrame(
    frameIndex: context.frameIndex,
    presentation: context.virtualControlsPresentation ?? .hidden
)

guard case .sliders(let sliderPresentation) = pendingFrame.presentation else {
    return
}

virtualControlsMetalPipeline.encode(
    sliderPresentation: sliderPresentation,
    presentation: envelope.presentation,
    colorPixelFormat: envelope.colorPixelFormat,
    depthStencilPixelFormat: envelope.depthStencilPixelFormat,
    into: encoder
)
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: encode(...)
// 修改后功能: pipeline 的输入改为 SliderVirtualControlsPresentation，渲染层不再依赖 VirtualControlsState。
func encode(
    sliderPresentation: SliderVirtualControlsPresentation,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    let layout = sliderPresentation.layout
    guard presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0,
          let viewport = fullSurfaceViewport(from: presentation),
          let scissorRect = fullSurfaceScissorRect(from: presentation) else {
        return
    }

    for axisLayout in layout.axisSliderLayouts {
        let axisState = sliderPresentation.axisState(for: axisLayout.kind)
        // ...
    }

    for buttonLayout in layout.buttonLayouts {
        let buttonState = sliderPresentation.buttonState(for: buttonLayout.kind)
        // ...
    }
}
```

### 4.2 `UIViewVirtualControlsRenderer.swift` 与 `UIViewVirtualControlsOverlayView.swift`

修改前，UIKit overlay 也直接把 `VirtualControlsState` 当作视图状态源。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数/作用域: renderFrame(_:)
// 修改前功能: UIView renderer 直接把 VirtualControlsState 赋给 overlayView.state。
if context.presentation?.isVisible == true {
    overlayView.state = context.virtualControls ?? .disabled
} else {
    overlayView.state = .disabled
}
```

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: state / draw(_:) / drawAxisSliders(layout:) / drawButtons(layout:)
// 修改前功能: overlay view 从 VirtualControlsState 里直接读取 layout 与 buttonState。
var state: VirtualControlsState = .disabled {
    didSet {
        let shouldHide = !state.isEnabled || state.layout == nil
        // ...
    }
}

override func draw(_ rect: CGRect) {
    guard let layout = state.layout else {
        return
    }

    drawAxisSliders(layout: layout)
    drawButtons(layout: layout)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数/作用域: renderFrame(_:)
// 修改后功能: UIView renderer 只负责把 VirtualControlsPresentation 分发给 overlay view。
if context.presentation?.isVisible == true {
    overlayView.presentation = context.virtualControlsPresentation ?? .hidden
} else {
    overlayView.presentation = .hidden
}
```

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: presentation / draw(_:) / drawAxisSliders(presentation:) / drawButtons(presentation:)
// 修改后功能: overlay view 按 presentation 分支绘制 slider 表现，并通过 sliderPresentation 读取 layout 与 buttonState。
var presentation: VirtualControlsPresentation = .hidden {
    didSet {
        let shouldHide = !presentation.isVisible
        // ...
    }
}

override func draw(_ rect: CGRect) {
    guard case .sliders(let sliderPresentation) = presentation else {
        return
    }

    drawAxisSliders(presentation: sliderPresentation)
    drawButtons(presentation: sliderPresentation)
}

private func drawAxisSliders(presentation sliderPresentation: SliderVirtualControlsPresentation) {
    let layout = sliderPresentation.layout
    for axisLayout in layout.axisSliderLayouts {
        let axisState = sliderPresentation.axisState(for: axisLayout.kind)
        // ...
    }
}
```

这一整组修改的真实含义是：两条 renderer 路径都已经只认 `VirtualControlsPresentation`，为后续 `touchpad` 切换渲染分支打好了边界。

## 5. 本轮没有改动的边界

为了让阶段二只做“状态/表现拆分”，本轮明确没有动这些地方：

- 没改 `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift`
- 没改 `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift`
- 没改 `GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift`
- 没改 `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
- 没改 `GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift`
- 没改 `GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift`
- 没实现真实的 `TouchpadVirtualControlsDriver`
- 没给 `VirtualControlsPresentation` 增加 `touchpad` 分支

也就是说，这一轮是一次结构性解耦：把引擎输入合同和 slider 渲染表现剥离开来，而不是开始实现触控板手势本身。

## 验证结果

```bash
# 文件路径: 本轮改动文件（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮新增与修改的状态/表现拆分相关文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift -> 无新增问题
GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift -> 无新增问题
GameEngine_Ver_2/Runtime/GameRuntime.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift -> 无新增问题
GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS Simulator" build
# 功能说明: 回归确认阶段二的状态/表现拆分与两条 iOS 虚拟控件渲染路径都已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段二的结构性拆分没有破坏 macOS 目标编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 本轮阶段二源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 包含 `10` 个已跟踪文件修改和 `1` 个新增未跟踪源码文件。
- `git diff --stat` 只统计了已跟踪文件，所以必须结合 `git status --short` 才能完整反映本轮实际改动面。
- 生成本记录后，`commit_records/20260421_102516_stage2_virtual_controls_state_presentation_split.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
