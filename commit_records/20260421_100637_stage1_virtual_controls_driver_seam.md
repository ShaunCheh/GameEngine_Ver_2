# 20260421_100637_stage1_virtual_controls_driver_seam

## 记录范围

- 本文件如实记录刚刚完成的“触控板策略化改造”阶段一源码修改，以及对应的验证结果。
- 文件名前缀时间戳 `20260421_100637` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `6` 个文件：
  - 已跟踪修改：`GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift`
  - 新增未跟踪：`GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift`
  - 新增未跟踪：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift`
  - 新增未跟踪：`GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift`
- 本轮没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（记录文件时间戳）
# 函数/命令: date +"%Y%m%d_%H%M%S"
# 功能说明: 获取本记录文件名与标题使用的实际时间戳。
20260421_100637
```

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录本轮“虚拟控件 driver seam”修改在生成 markdown 记录前的真实工作树状态；当前共有 3 个已跟踪源码文件修改，外加 3 个新增源码文件。
 M GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift
```

```bash
# 文件路径: 项目根目录（本轮源码差异统计）
# 函数/命令: git diff --stat
# 功能说明: 统计本轮已跟踪源码文件的差异规模；这里不会把 3 个新增未跟踪文件计入 diff stat，所以需要结合 git status 一起理解实际改动面。
 GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift |  14 +-
 .../Platform/iOS/iOSViewController.swift           |   9 +-
 .../InputSemantics/VirtualControlsSystem.swift     | 240 +++------------------
 3 files changed, 44 insertions(+), 219 deletions(-)
```

从当前 changes 看，这一轮不是开始实现 `touchpad` 的手势映射或渲染表现，而是先完成阶段一骨架调整：

1. 为虚拟控件输入增加 `inputMode` 概念。
2. 为输入语义抽出 `VirtualControlsInputDriver` 协议。
3. 把现有 slider 触摸捕获与轴值构建逻辑整体迁到 `SliderVirtualControlsDriver`。
4. 让 iOS 启动装配层能够把 `inputMode` 配置透传到 `VirtualControlsSystem`。
5. 对 `touchpad` 模式先只保留 seam 和 fallback，不在这一轮提前实现手势行为。

## 1. `VirtualControlsSystem.swift`：从“全量实现”收口为协调器

修改前，`VirtualControlsSystem` 自己持有 slider/button 的触摸跟踪状态，并在一个类型里同时负责：

- 解析 `VirtualControlsLayout`
- 捕获新触摸
- 构建 axis/button 状态
- 应用方向 dead zone
- 过滤被消费的 touch

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: processFrameInput(_:) 与私有状态
// 修改前功能: VirtualControlsSystem 直接持有 axis/button touch IDs，并在本类型内部完成布局解析、触摸捕获、轴值计算和状态组装。
private let configuration: Configuration
private var axisTouchIDs: [VirtualAxisKind: Int] = [:]
private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]

func processFrameInput(_ context: inout RuntimeFrameContext) {
    guard let presentation = context.presentation,
          presentation.isVisible,
          presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0,
          let viewportLayout = context.viewportLayout,
          let layout = VirtualControlsLayout.make(
              presentation: presentation,
              viewportLayout: viewportLayout,
              viewportID: .virtualControls,
              handedness: configuration.handedness
          )
    else {
        reset()
        context.virtualControls = .disabled
        context.gameplayInput = context.rawInput
        return
    }

    let previousAxisTouchIDs = axisTouchIDs
    let previousButtonTouchIDs = buttonTouchIDs
    var consumedTouchIDs: Set<Int> = []

    captureNewTouches(
        from: context.rawInput.touchesBeganThisFrame,
        layout: layout,
        consumedTouchIDs: &consumedTouchIDs
    )
    let axisStates = buildAxisStates(
        inputFrame: context.rawInput,
        layout: layout,
        previousAxisTouchIDs: previousAxisTouchIDs,
        consumedTouchIDs: &consumedTouchIDs
    )
    let buttonStates = buildButtonStates(
        inputFrame: context.rawInput,
        layout: layout,
        previousButtonTouchIDs: previousButtonTouchIDs,
        consumedTouchIDs: &consumedTouchIDs
    )
    // ... 后续继续在本类型里组装 state 并过滤输入
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: Configuration / init(configuration:) / processFrameInput(_:) / makeInputDriver(for:)
// 修改后功能: VirtualControlsSystem 只保留配置、driver 选择、frame 协调与输入过滤；具体 slider 语义改由 driver 负责。
struct Configuration {
    var handedness: VirtualControlsHandedness = .leftMovementRightActions
    var steeringDeadZoneRatio: CGFloat = 0.12
    var inputMode: VirtualControlsInputMode = .sliders
}

private let configuration: Configuration
private let inputDriver: any VirtualControlsInputDriver

convenience init() {
    self.init(configuration: Configuration())
}

init(configuration: Configuration) {
    self.configuration = configuration
    self.inputDriver = Self.makeInputDriver(for: configuration.inputMode)
}

func processFrameInput(_ context: inout RuntimeFrameContext) {
    guard let presentation = context.presentation,
          presentation.isVisible,
          presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0,
          let viewportLayout = context.viewportLayout,
          let frameResult = inputDriver.processFrame(
              inputFrame: context.rawInput,
              presentation: presentation,
              viewportLayout: viewportLayout,
              configuration: configuration
          )
    else {
        reset()
        context.virtualControls = .disabled
        context.gameplayInput = context.rawInput
        return
    }

    currentState = frameResult.state
    context.virtualControls = frameResult.state
    context.gameplayInput = filteredInputFrame(
        from: context.rawInput,
        excludingTouchIDs: frameResult.state.consumedTouchIds
    )
}

private static func makeInputDriver(for mode: VirtualControlsInputMode) -> any VirtualControlsInputDriver {
    switch mode {
    case .sliders:
        return SliderVirtualControlsDriver()
    case .touchpad:
        NSLog(
            "[VirtualControlsSystem] kind=inputModeFallback requested=%@ fallback=%@",
            mode.rawValue,
            VirtualControlsInputMode.sliders.rawValue
        )
        return SliderVirtualControlsDriver()
    }
}
```

这一步的真实语义变化是：

1. `VirtualControlsSystem.Configuration` 新增了 `inputMode`，为后续 `slider` / `touchpad` 切换预留正式入口。
2. `VirtualControlsSystem` 不再直接持有 `axisTouchIDs` / `buttonTouchIDs`。
3. `processFrameInput(_:)` 改为“请求 driver 产出 `VirtualControlsFrameResult`，然后统一过滤被消费的 touch”。
4. 这一轮的 `touchpad` 仍未落地；如果传入 `.touchpad`，目前会明确 fallback 到 `SliderVirtualControlsDriver()`，这是刻意保留 seam 而不是半成品实现。

## 2. `VirtualControlsInputMode.swift`：新增输入模式枚举

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift
// 函数/作用域: 文件级枚举定义
// 修改前情况: 文件不存在（本轮新增，用来承载虚拟控件输入模式的正式枚举）。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift
// 函数/作用域: VirtualControlsInputMode / init?(launchEnvironmentValue:)
// 修改后功能: 定义虚拟控件输入模式枚举，并支持从 iOS 启动环境变量解析输入模式。
enum VirtualControlsInputMode: String {
    case sliders
    case touchpad
}

extension VirtualControlsInputMode {
    init?(launchEnvironmentValue: String) {
        switch launchEnvironmentValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() {
        case "slider", "sliders":
            self = .sliders
        case "touchpad", "touch_pad", "touch-pad":
            self = .touchpad
        default:
            return nil
        }
    }
}
```

这一步只建立枚举与配置入口，不引入任何 `touchpad` 行为逻辑。

## 3. `VirtualControlsInputDriver.swift`：新增 driver 合同

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
// 函数/作用域: 文件级协议定义
// 修改前情况: 文件不存在（本轮新增，用来承载输入 driver 合同与 frame 结果封装）。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift
// 函数/作用域: VirtualControlsFrameResult / VirtualControlsInputDriver
// 修改后功能: 抽出虚拟控件输入 driver 的统一协议，让不同输入模式都能通过同一 seam 向协调器返回每帧状态。
struct VirtualControlsFrameResult {
    var state: VirtualControlsState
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

这一步把“每帧如何从 raw input 生成虚拟控件状态”的合同从 `VirtualControlsSystem` 身上剥离出来，后续新增 `TouchpadVirtualControlsDriver` 时就不需要再把整套逻辑塞回协调器。

## 4. `SliderVirtualControlsDriver.swift`：新增 slider 模式实现

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: 文件级 driver 实现
// 修改前情况: 文件不存在（修改前 slider 触摸捕获、轴值计算、按钮命中逻辑都在 VirtualControlsSystem 里）。
// 文件不存在
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift
// 函数/作用域: processFrame(...) / buildAxisStates(...) / buildButtonStates(...)
// 修改后功能: 把原来写在 VirtualControlsSystem 内部的 slider 语义逻辑整体迁出，保持既有行为不变。
@MainActor
final class SliderVirtualControlsDriver: VirtualControlsInputDriver {
    let mode: VirtualControlsInputMode = .sliders

    private var axisTouchIDs: [VirtualAxisKind: Int] = [:]
    private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]

    func processFrame(
        inputFrame: InputFrame,
        presentation: PresentationState,
        viewportLayout: ViewportLayout,
        configuration: VirtualControlsSystem.Configuration
    ) -> VirtualControlsFrameResult? {
        guard let layout = VirtualControlsLayout.make(
            presentation: presentation,
            viewportLayout: viewportLayout,
            viewportID: .virtualControls,
            handedness: configuration.handedness
        ) else {
            return nil
        }

        let previousAxisTouchIDs = axisTouchIDs
        let previousButtonTouchIDs = buttonTouchIDs
        var consumedTouchIDs: Set<Int> = []

        captureNewTouches(
            from: inputFrame.touchesBeganThisFrame,
            layout: layout,
            consumedTouchIDs: &consumedTouchIDs
        )

        let axisStates = buildAxisStates(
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

        var state = VirtualControlsState.idle(layout: layout)
        state.axes = axisStates
        state.buttons = buttonStates
        state.consumedTouchIds = consumedTouchIDs
        return VirtualControlsFrameResult(state: state)
    }
}
```

这里的关键点不是“发明新逻辑”，而是把旧逻辑按原语义搬运到新 seam 上：

1. 仍然使用 `VirtualControlsLayout.make(...)` 解析下方 `virtualControls` 区域的 slider 布局。
2. 仍然使用 `axisTouchIDs` / `buttonTouchIDs` 跟踪每个 slider / button 绑定的 touch。
3. 仍然沿用方向 dead zone 与 `VirtualControlsState.idle(layout:)` 的状态构造方式。
4. 也就是说，这一轮的 driver 抽取是“骨架调整”，不是交互语义重写。

## 5. `iOSViewController.swift`：把 `inputMode` 注入 `VirtualControlsSystem`

修改前，`iOSViewController` 只有 `virtualControlsRenderMode`，并且直接构造默认的 `VirtualControlsSystem()`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 成员变量与 init(...)
// 修改前功能: iOSViewController 只区分虚拟控件渲染模式，不区分输入模式；VirtualControlsSystem 使用默认配置直接创建。
private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
private let splitViewportConfiguration: SplitVerticalViewportConfiguration
private let frameDriver = iOSDisplayLinkFrameDriver()
private let virtualControlsSystem = VirtualControlsSystem()

init(
    virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal,
    splitViewportConfiguration: SplitVerticalViewportConfiguration = SplitVerticalViewportConfiguration()
) {
    self.virtualControlsRenderMode = virtualControlsRenderMode
    self.splitViewportConfiguration = splitViewportConfiguration
    super.init(nibName: nil, bundle: nil)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 成员变量与 init(...)
// 修改后功能: iOSViewController 新增 virtualControlsInputMode，并把它注入 VirtualControlsSystem.Configuration。
private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
private let virtualControlsInputMode: VirtualControlsInputMode
private let splitViewportConfiguration: SplitVerticalViewportConfiguration
private let frameDriver = iOSDisplayLinkFrameDriver()
private lazy var virtualControlsSystem: VirtualControlsSystem = {
    var configuration = VirtualControlsSystem.Configuration()
    configuration.inputMode = virtualControlsInputMode
    return VirtualControlsSystem(configuration: configuration)
}()

init(
    virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal,
    virtualControlsInputMode: VirtualControlsInputMode = .sliders,
    splitViewportConfiguration: SplitVerticalViewportConfiguration = SplitVerticalViewportConfiguration()
) {
    self.virtualControlsRenderMode = virtualControlsRenderMode
    self.virtualControlsInputMode = virtualControlsInputMode
    self.splitViewportConfiguration = splitViewportConfiguration
    super.init(nibName: nil, bundle: nil)
}
```

这一步让 iOS 平台装配层具备了“渲染模式”和“输入模式”两条独立配置通道，但当前 renderer 仍保持原状。

## 6. `iOSAppDelegate.swift`：接入启动环境变量与日志

修改前，`iOSAppDelegate` 的 `LaunchConfiguration` 里只有 `virtualControlsRenderMode` 和 `gameplayHeightRatio`，没有 `virtualControlsInputMode`。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数/作用域: LaunchConfiguration / LaunchEnvironmentKey / resolvedLaunchConfiguration() / logLaunchConfiguration(_:)
// 修改前功能: 启动配置只支持虚拟控件渲染模式和 gameplayHeightRatio，不支持输入模式。
private struct LaunchConfiguration {
    var virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal
    var splitViewportConfiguration = SplitVerticalViewportConfiguration()
}

private enum LaunchEnvironmentKey {
    static let virtualControlsRenderMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE"
    static let gameplayHeightRatio = "GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO"
}

let viewController = iOSViewController(
    virtualControlsRenderMode: launchConfiguration.virtualControlsRenderMode,
    splitViewportConfiguration: launchConfiguration.splitViewportConfiguration
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数/作用域: LaunchConfiguration / LaunchEnvironmentKey / resolvedLaunchConfiguration() / logLaunchConfiguration(_:)
// 修改后功能: 启动配置新增 virtualControlsInputMode，并把解析结果传给 iOSViewController，同时写入启动日志。
private struct LaunchConfiguration {
    var virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal
    var virtualControlsInputMode: VirtualControlsInputMode = .sliders
    var splitViewportConfiguration = SplitVerticalViewportConfiguration()
}

private enum LaunchEnvironmentKey {
    static let virtualControlsRenderMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE"
    static let virtualControlsInputMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_INPUT_MODE"
    static let gameplayHeightRatio = "GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO"
}

if let inputModeValue = environment[LaunchEnvironmentKey.virtualControlsInputMode],
   let inputMode = VirtualControlsInputMode(launchEnvironmentValue: inputModeValue) {
    launchConfiguration.virtualControlsInputMode = inputMode
}

let viewController = iOSViewController(
    virtualControlsRenderMode: launchConfiguration.virtualControlsRenderMode,
    virtualControlsInputMode: launchConfiguration.virtualControlsInputMode,
    splitViewportConfiguration: launchConfiguration.splitViewportConfiguration
)
```

这一步的真实效果是：iOS 启动层已经能识别 `GAMEENGINE_IOS_VIRTUAL_CONTROLS_INPUT_MODE`，但当前可见行为仍然只有 slider，因为 `.touchpad` 还没有被实现为独立 driver。

## 7. 本轮没有改动的边界

为了让阶段一只完成 seam，不提前进入阶段二/三，本轮明确没有动这些地方：

- 没改 `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift`
- 没改 `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift`
- 没改 `GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift`
- 没改 `GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift`
- 没改 `GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift`
- 没改 `GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift`
- 没改 `GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift`
- 没实现真实的 `TouchpadVirtualControlsDriver`

也就是说，这一轮是一次“输入骨架解耦”改造，而不是 `touchpad` 手势、渲染表现或车辆控制语义的正式实现。

## 验证结果

```bash
# 文件路径: 本轮改动文件（IDE 诊断）
# 函数/命令: ReadLints(paths: [...])
# 功能说明: 检查本轮新增与修改的输入语义、iOS 装配文件是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputMode.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsInputDriver.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/SliderVirtualControlsDriver.swift -> 无新增问题
GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/iOSViewController.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（iOS Simulator Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS Simulator" build
# 功能说明: 回归确认阶段一的 driver seam 与 iOS 启动配置接线已被 iOS 目标正确编译。
Result: Build Succeeded
```

```bash
# 文件路径: 项目根目录（macOS Debug 构建）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认阶段一输入骨架调整没有破坏 macOS 目标编译路径。
Result: Build Succeeded
```

## 当前工作区结论

- 本轮阶段一源码改动已经完成，并通过 `ReadLints` 与 iOS/macOS Debug 构建验证。
- 生成本记录前，源码 worktree 包含 `3` 个已跟踪文件修改和 `3` 个新增未跟踪源码文件。
- `git diff --stat` 只统计了已跟踪文件，所以必须结合 `git status --short` 才能完整反映本轮实际改动面。
- 生成本记录后，`commit_records/20260421_100637_stage1_virtual_controls_driver_seam.md` 会作为新的未跟踪记录文件出现在工作区中。
- 本轮没有提交代码。
