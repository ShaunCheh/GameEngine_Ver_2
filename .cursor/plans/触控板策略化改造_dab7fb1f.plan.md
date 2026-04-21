---
name: 触控板策略化改造
overview: 按方案三把 iOS 下方虚拟操控区从“滑条专用实现”重构为“协调器 + 可插拔输入 driver + 渲染 presentation”的架构，先保持 slider 行为不变，再新增 touchpad 模式。计划先对比当前与目标模块划分，再给出手指输入到车辆状态改变的时序和关键数据结构，最后按阶段落地。
todos:
  - id: phase-1-driver-seam
    content: 新增 input mode 与 driver 协议，并先把现有 slider 逻辑迁入 SliderVirtualControlsDriver，保持行为不变
    status: pending
  - id: phase-2-state-presentation-split
    content: 把引擎输入状态与渲染 presentation 从 VirtualControlsState 中拆开，更新 RuntimeFrameContext 和两套 renderer
    status: pending
  - id: phase-3-touchpad-driver
    content: 实现 TouchpadVirtualControlsDriver，完成相对位移映射、touch 捕获与松手归零
    status: pending
  - id: phase-4-touchpad-presentation
    content: 实现 touchpad 的 Metal/UIView presentation 分支，确保渲染和输入语义一致
    status: pending
  - id: phase-5-validation-cleanup
    content: 完成 iOS/macOS 构建与交互回归，清理 slider-only 过渡字段和兼容分支
    status: pending
isProject: false
---

# 触控板策略化改造计划

## 默认假设

- 模式切换先通过 iOS 侧枚举配置接入：由 [GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift](GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift) 传到 [GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](GameEngine_Ver_2/Platform/iOS/iOSViewController.swift)，再进入 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift) 的配置；第一阶段不新增运行时设置 UI。
- `touchpad` 模式只输出 `steering` 与 `throttle`；`brake = 0`，键盘刹车路径保持现状，因此 [GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift](GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift) 的键盘合并策略可以继续复用。
- 位移语义以“手指按下时的锚点”为原点；`touchEnded` / `touchCancelled` 立即把方向、油门归零。
- 这次改造的根因目标不是在现有 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift) 里继续堆 `switch`，而是拆开“输入语义”和“渲染表现”，让 slider 与 touchpad 都挂在同一个 driver/presenter 骨架上。

## 当前与目标模块划分对比

```mermaid
%% 图示: 当前与目标模块划分对比
flowchart LR
    subgraph currentArch["当前模块划分"]
        iosTouchNow["iOSGameView<br/>触摸入口"]
        runtimeNow["GameRuntime<br/>事件采样与调度"]
        vcSystemNow["VirtualControlsSystem<br/>触摸消费 + Slider语义 + 状态构建"]
        layoutNow["VirtualControlsLayout<br/>滑条/按钮几何"]
        stateNow["VirtualControlsState<br/>轴值 + 布局 + 滑条显示状态"]
        engineNow["RacingGameEngine<br/>VehicleInputMappingSystem"]
        rendererNow["VirtualControlsMetal/UIView<br/>直接读取滑条状态"]
        iosTouchNow --> runtimeNow --> vcSystemNow
        vcSystemNow --> layoutNow
        vcSystemNow --> stateNow
        stateNow --> engineNow
        stateNow --> rendererNow
    end

    subgraph targetArch["目标模块划分（方案三）"]
        iosTouchTarget["iOSGameView<br/>触摸入口"]
        runtimeTarget["GameRuntime<br/>事件采样与调度"]
        vcCoordinator["VirtualControlsSystem<br/>协调器"]
        geometryTarget["ViewportLayoutGeometry<br/>下方控制区边界"]
        inputDriver["VirtualControlsInputDriver<br/>SliderDriver / TouchpadDriver"]
        stateTarget["VirtualControlsState<br/>统一轴值总线"]
        presentationTarget["VirtualControlsPresentation<br/>渲染快照"]
        engineTarget["RacingGameEngine<br/>VehicleInputMappingSystem"]
        rendererTarget["VirtualControlsMetal/UIView<br/>按Presentation绘制"]
        iosTouchTarget --> runtimeTarget --> vcCoordinator
        vcCoordinator --> geometryTarget
        vcCoordinator --> inputDriver
        inputDriver --> stateTarget
        inputDriver --> presentationTarget
        stateTarget --> engineTarget
        presentationTarget --> rendererTarget
    end
```



## 手指输入到车辆状态改变的时序

```mermaid
%% 图示: 手指输入到车辆状态改变时序
sequenceDiagram
    participant finger as "手指"
    participant iosView as "iOSGameView"
    participant runtime as "GameRuntime"
    participant vcSystem as "VirtualControlsSystem"
    participant driver as "TouchpadVirtualControlsDriver"
    participant vcState as "VirtualControlsState"
    participant racingEngine as "RacingGameEngine"
    participant inputMap as "VehicleInputMappingSystem"
    participant playerCar as "PlayerCarState"

    finger->>iosView: touchBegan / touchMoved / touchEnded
    iosView->>runtime: onRawInput(RawInputEvent)
    runtime->>runtime: sampleFrame -> InputFrame
    runtime->>vcSystem: processFrameInput(context)
    vcSystem->>driver: processFrame(inputFrame, presentation, viewportLayout)
    driver->>driver: track anchor and current touch
    driver->>vcState: build steering / throttle / brake
    vcSystem->>runtime: write state + presentation + consumedTouchIds
    runtime->>racingEngine: update(input, virtualControls)
    racingEngine->>inputMap: update(world, context)
    inputMap->>playerCar: steeringInput / throttleInput / brakeInput
    Note over driver,playerCar: touch end => zero axes
```



## 关键数据结构

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift（拟新增）
enum VirtualControlsInputMode {
    case sliders
    case touchpad
}

extension VirtualControlsSystem.Configuration {
    var inputMode: VirtualControlsInputMode
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift（拟新增）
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

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/TouchpadGestureState.swift（拟新增）
struct TouchpadGestureState {
    var touchID: Int?
    var anchorPoint: CGPoint?
    var currentPoint: CGPoint?
    var steering: CGFloat = 0
    var throttle: CGFloat = 0
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift（拟修改）
struct VirtualControlsState {
    var isEnabled = false
    var mode: VirtualControlsInputMode = .sliders
    var axes: [VirtualAxisKind: VirtualAxisState] = [:]
    var consumedTouchIds: Set<Int> = []
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift（拟新增）
enum VirtualControlsPresentation {
    case hidden
    case sliders(SliderControlsPresentation)
    case touchpad(TouchpadControlsPresentation)
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift（拟修改）
struct RuntimeFrameContext {
    var virtualControls: VirtualControlsState?
    var virtualControlsPresentation: VirtualControlsPresentation?
}
```

## 分阶段实施

### 阶段一

先建立 mode 开关与 driver seam，但不改变现有 slider 行为。把新的 `VirtualControlsInputMode` 从 [GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift](GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift) 透传到 [GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](GameEngine_Ver_2/Platform/iOS/iOSViewController.swift) 和 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift)，新增 `VirtualControlsInputDriver` 协议，并用一个 `SliderVirtualControlsDriver` 先把当前 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift) 里的滑条触摸捕获、轴值计算、按钮命中逻辑整体迁出去。这个阶段保留 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift) 和现有 `VirtualControlsState` 形态不动，目标是先把“协调器”和“具体模式实现”拆开，形成可替换骨架。完成标志是 slider 模式的触摸行为、HUD 点击互不干扰，且当前渲染路径无回归。

### 阶段二

做真正的根因拆分，把“引擎输入状态”和“渲染表现状态”分离。这里要在 [GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift](GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift) 与 [GameEngine_Ver_2/Runtime/GameRuntime.swift](GameEngine_Ver_2/Runtime/GameRuntime.swift) 中新增 `virtualControlsPresentation`，并把 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift) 从“带布局、带 thumbCenter 的 slider-centric 状态”瘦身为“只给引擎看的统一轴值总线”；同时把当前 slider 渲染所需的几何、颜色、活跃轨迹整理成 `SliderControlsPresentation`。随后把 [GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift)、[GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift)、[GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift](GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift) 与 [GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift](GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift) 改为消费 `VirtualControlsPresentation`。完成标志是：引擎侧仍然只看 `VirtualControlsState`，渲染侧不再依赖 slider 专用 `VirtualAxisSliderState` 细节。

### 阶段三

在新骨架上实现 `TouchpadVirtualControlsDriver`。它复用 [GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift](GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift) 提供的 `ViewportID.virtualControls` 有效边界，而不是重新发明底部区域几何。`touchBegan` 落在下方控制区时捕获单指并记录 `anchorPoint`；`touchMoved` 时根据 `currentPoint - anchorPoint` 计算相对位移，并做两条归一化映射：`steering = clamp(dx / horizontalTravel, -1...1)`，`throttle = clamp(max(anchorY - currentY, 0) / verticalTravel, 0...1)`；向下拖动只会把油门压回 `0`，不会产生刹车；`touchEnded` / `touchCancelled` 则立即清空 tracked touch 并输出零轴值。这个阶段还要保证沿用 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift) 当前“消费 touch id 并从 `gameplayInput` 剔除”的语义，确保底部触摸不会漏到游戏主输入。

### 阶段四

补齐 touchpad 的 presentation 与渲染切换。这里不再让 [GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift) 和 [GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift](GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift) 假设“一定有滑条槽、填充条、圆形 thumb、A/B 按钮”，而是让它们 switch 在 `VirtualControlsPresentation` 上。`touchpad` 分支第一版只需要画最小可辨识的控制区视觉：一个下方 pad 边界，加一个可选的活动触点/偏移指示；明确不画按钮，也不画油门/刹车滑槽。这样渲染层才会和输入语义同步，避免逻辑已经换成触控板、画面仍是滑条的错位。完成标志是 `slider` 与 `touchpad` 两种模式的视觉和交互语义一致。

### 阶段五

做回归验证、清理过渡层，并确认 macOS 路径不受影响。验证矩阵至少覆盖四组 iOS 组合：`slider + metal`、`slider + uiView`、`touchpad + metal`、`touchpad + uiView`。行为上要确认：只有下方控制区会捕获 touch；上半区 gameplay 和顶部 HUD 仍按原路径工作；`touchEnded` / `touchCancelled` 后方向和油门立即归零；向下拖动不会产生刹车；键盘刹车仍能和 touchpad 共存；[GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift](GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift) 无需知道触控板几何。编译回归则至少跑 iOS Simulator 与 macOS build。完成后再移除 `VirtualControlsState` 中遗留的 slider-only 字段、`VirtualControlsSystem` 内的临时兼容分支，以及不再被 renderer 使用的旧布局依赖。

## 明确不动点

- [GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift](GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift) 与 [GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift](GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift) 继续作为“下方控制区”的唯一边界来源，不在 input driver 里复制一套底部区域数学。
- [GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSGameView.swift](GameEngine_Ver_2/Platform/iOS/iOSGameView.swift) 到 `InputFrame` 的原始触摸采样链路保持不变，不把 touchpad 几何判断下沉到 UIKit 层。
- [GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift](GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift) 和 [GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift](GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift) 只消费统一轴值，不承载底部触控板的几何/手势解释逻辑。

## 风险与控制点

- 最大风险是第二阶段的“状态/渲染拆分”会同时碰 `RuntimeFrameContext`、`VirtualControlsState` 与两套 renderer。为降低风险，必须先让 `SliderVirtualControlsDriver` 单独接管旧行为，再做 presentation 拆分，这样每一阶段都能用 slider 模式回归。
- 第二个风险是 touchpad 数学参数选取。`horizontalTravel` / `verticalTravel` 建议放进 `VirtualControlsSystem.Configuration` 或 touchpad 专用配置里，默认值先与下方控制区宽高成比例，避免把魔法常量散落在 driver 内部。
- 第三个风险是渲染和输入脱节。为此 `TouchpadVirtualControlsDriver` 与 `TouchpadControlsPresentation` 必须同阶段交付，不能只做输入不做表现。

