# 20260409_212349_stage8_virtual_controls_overlay

## 记录范围

- 本文件如实记录“实施阶段 8”后工作区里的本轮改动。
- 记录内容参考了当前 `git status`、相关文件的 `git diff`、现有源码与本轮验证输出，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是在不回写 `RawInputEvent`、不污染 `InputSystem`、不让平台层理解游戏语义的前提下，为 iOS 接入独立的虚拟摇杆 / 虚拟按键语义层和自绘 overlay。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Engine/EngineCore.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
- 新增文件：
  - `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift`
  - `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift`
  - `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift`
  - `GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift`

```text
# 路径: 工作区状态 | 函数: git status --short
# 功能说明: 下面是本轮记录时与阶段 8 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Engine/EngineCore.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/
?? GameEngine_Ver_2/Runtime/UI/
```

## 1. `RuntimeFrameContext` 从“只读输入快照”升级成“可变 gameplay 输入管线”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameContext, processFrameInput(_:)
// 修改前功能: 输入消费者只能观察 InputFrame，不能在 runtime 主循环里把被消费的触点从 gameplay 输入中剥离。
import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var input: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    func processFrameInput(_ context: RuntimeFrameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: RuntimeFrameContext, processFrameInput(_:)
// 修改后功能: 把 rawInput 和 gameplayInput 分开，并允许输入语义层原地改写 gameplayInput，同时挂载 virtualControls 语义结果。
import Foundation

struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var virtualControls: VirtualControlsState?
}

@MainActor
protocol RuntimeFrameInputConsumer: AnyObject {
    // Runs after raw events are sampled into an InputFrame, before engine update.
    // Consumers can rewrite gameplayInput and attach higher-level semantics.
    func processFrameInput(_ context: inout RuntimeFrameContext)
}
```

变更说明：

- `rawInput` 保留原始多点触摸全量信息
- `gameplayInput` 作为后续交给 engine 的已过滤输入
- `virtualControls` 让 runtime 可以把独立语义层结果继续传给后续渲染器和 engine

## 2. `EngineCore` 增加虚拟控件感知扩展接口

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: update(deltaTime:input:)
// 修改前功能: engine 只有基础输入入口，没有显式挂点来接收虚拟控件独立语义。
@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/EngineCore.swift | 函数: update(deltaTime:input:virtualControls:)
// 修改后功能: 增加可选扩展协议，让后续 gameplay 可以同时拿到过滤后的 gameplayInput 和独立的 VirtualControlsState。
@MainActor
protocol EngineCore: AnyObject {
    func update(deltaTime: TimeInterval, input: InputFrame)
}

@MainActor
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}
```

变更说明：

- `PlaceholderEngineCore` 仍然只实现基础接口
- 后续需要独立消费虚拟摇杆/虚拟按钮语义的 gameplay，可以选择实现 `VirtualControlsAwareEngineCore`

## 3. `GameRuntime` 主循环升级成“原始输入 -> 语义层 -> gameplay 输入 -> 渲染”

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), dispatchFrameInputConsumers(_)
// 修改前功能: runtime 虽然有阶段 7 的扩展挂点，但消费者拿到的是只读上下文，engine 仍然直接吃未过滤的 InputFrame。
func onFrame(deltaTime: TimeInterval) {
    guard runState == .running else { return }

    frameIndex += 1
    lastDeltaTime = deltaTime

    let pendingEvents = inputQueue.drainPendingEvents()
    let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
    let frameContext = RuntimeFrameContext(
        frameIndex: frameIndex,
        deltaTime: deltaTime,
        input: inputFrame,
        renderSurface: currentRenderSurfaceSnapshot()
    )

    logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count, inputFrame: inputFrame)
    dispatchFrameInputConsumers(frameContext)
    engine.update(deltaTime: deltaTime, input: inputFrame)
    dispatchFrameRenderers(frameContext)
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: onFrame(deltaTime:), dispatchFrameInputConsumers(_:), updateEngine(with:)
// 修改后功能: 先生成 rawInput，再让语义层改写 gameplayInput，最后按需要把 VirtualControlsState 交给 engine 和 renderer。
func onFrame(deltaTime: TimeInterval) {
    guard runState == .running else { return }

    frameIndex += 1
    lastDeltaTime = deltaTime

    let pendingEvents = inputQueue.drainPendingEvents()
    let rawInputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
    var frameContext = RuntimeFrameContext(
        frameIndex: frameIndex,
        deltaTime: deltaTime,
        rawInput: rawInputFrame,
        gameplayInput: rawInputFrame,
        renderSurface: currentRenderSurfaceSnapshot(),
        virtualControls: nil
    )

    dispatchFrameInputConsumers(&frameContext)
    logFrame(
        deltaTime: deltaTime,
        pendingEventCount: pendingEvents.count,
        inputFrame: frameContext.rawInput,
        virtualControls: frameContext.virtualControls
    )
    updateEngine(with: frameContext)
    dispatchFrameRenderers(frameContext)
}

private func dispatchFrameInputConsumers(_ context: inout RuntimeFrameContext) {
    for consumer in frameInputConsumers {
        consumer.processFrameInput(&context)
    }
}

private func updateEngine(with context: RuntimeFrameContext) {
    if let engine = engine as? any VirtualControlsAwareEngineCore {
        engine.update(
            deltaTime: context.deltaTime,
            input: context.gameplayInput,
            virtualControls: context.virtualControls ?? .disabled
        )
        return
    }

    engine.update(deltaTime: context.deltaTime, input: context.gameplayInput)
}
```

变更说明：

- 现在真正实现了“rawInput 与 gameplayInput 分层”
- `VirtualControlsSystem` 可以消耗自己的触点，但不会改写基础输入系统
- `engine.update(...)` 拿到的是过滤后的 `gameplayInput`

## 4. `GameRuntime` 按帧日志补上虚拟控件摘要

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:)
// 修改前功能: 只会输出键盘、鼠标、触摸摘要，不会显示虚拟摇杆向量、按钮状态和 consumedTouchIds。
private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
    let hasInputChanges =
        pendingEventCount > 0
        || !inputFrame.pressedKeysThisFrame.isEmpty
        || !inputFrame.releasedKeysThisFrame.isEmpty
        || !inputFrame.changedTouches.isEmpty

    // ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: logFrame(deltaTime:pendingEventCount:inputFrame:virtualControls:), hasVirtualControlsChanges(_:), virtualControlsSummary(_:)
// 修改后功能: 只要虚拟摇杆/按钮状态有变化，就把虚拟控件语义和 consumedTouchIds 一起打印到统一帧日志里。
private func logFrame(
    deltaTime: TimeInterval,
    pendingEventCount: Int,
    inputFrame: InputFrame,
    virtualControls: VirtualControlsState?
) {
    let hasInputChanges =
        pendingEventCount > 0
        || !inputFrame.pressedKeysThisFrame.isEmpty
        || !inputFrame.releasedKeysThisFrame.isEmpty
        || !inputFrame.changedTouches.isEmpty
        || hasVirtualControlsChanges(virtualControls)

    // ...

    if let virtualControlsSummary = virtualControlsSummary(virtualControls) {
        fields.append("virtualControls={\(virtualControlsSummary)}")
    }
}

private func virtualControlsSummary(_ virtualControls: VirtualControlsState?) -> String? {
    guard let virtualControls, virtualControls.isEnabled else {
        return nil
    }

    let consumedTouchIDs = virtualControls.consumedTouchIds.sorted().map(String.init).joined(separator: ",")
    return "... consumedTouchIds=[\(consumedTouchIDs)]"
}
```

变更说明：

- 统一日志现在能直接看出：
  - 摇杆是否激活
  - 摇杆归一化向量和力度
  - 按钮按下 / 本帧按下 / 本帧释放
  - 哪些触点被虚拟控件消费

## 5. 新增虚拟控件布局层，专门处理 safe area / 尺寸 / 布局

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 8 之前没有独立布局层，虚拟控件的位置、大小和 safe area 适配还没有正式抽象。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: make(for:handedness:), buttonLayout(for:)
// 修改后功能: 根据 render surface 尺寸和 safe area 生成摇杆区域、按钮中心、半径和命中范围。
import CoreGraphics
import Foundation

enum VirtualControlsHandedness: String {
    case leftMovementRightActions
    case rightMovementLeftActions
}

enum VirtualControlButtonKind: String, CaseIterable, Hashable {
    case primary
    case secondary
}

struct VirtualControlsLayout: Equatable {
    var handedness: VirtualControlsHandedness
    var joystickBaseCenter: CGPoint
    var joystickBaseRadius: CGFloat
    var joystickKnobRadius: CGFloat
    var joystickActivationFrame: CGRect
    var buttonLayouts: [VirtualControlButtonLayout]

    static func make(
        for surface: RenderSurfaceSnapshot,
        handedness: VirtualControlsHandedness = .leftMovementRightActions
    ) -> VirtualControlsLayout {
        // 根据 safe area、屏幕宽高和横竖屏动态生成布局
    }
}
```

变更说明：

- 摇杆布局和按钮布局都从 `RenderSurfaceSnapshot` 推导
- 已经预留 `handedness`，后面切左右手布局不用重写语义层
- 本轮验证中还进一步收紧了副按钮位置和 `hitRadius`，避免它误吞中间自由触摸

## 6. 新增虚拟控件状态层，独立表达摇杆、按钮和 consumedTouchIds

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 8 之前没有独立的虚拟控件状态模型，语义层和自绘层都没有稳定的共享状态对象。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift | 函数: buttonState(for:), idle(layout:)
// 修改后功能: 统一承载摇杆状态、按钮状态、布局和 consumedTouchIds，供 runtime、engine 和 overlay 共享。
import CoreGraphics
import Foundation

struct VirtualJoystickState: Equatable {
    var touchID: Int?
    var knobPosition: CGPoint = .zero
    var displacement: CGVector = .zero
    var normalizedVector: CGVector = .zero
    var magnitude: CGFloat = 0
    var isActive = false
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
    var joystick: VirtualJoystickState = .inactive
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = defaultButtons()
    var consumedTouchIds: Set<Int> = []
}
```

变更说明：

- 输入语义判定和 overlay 绘制都读同一个 `VirtualControlsState`
- 没有把绘制信息和事件判定写进同一个对象里

## 7. 新增 `VirtualControlsSystem`，稳定锁定触点并过滤 `gameplayInput`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 8 之前没有独立虚拟控件语义层，也没有地方产出 consumedTouchIds 或过滤 gameplayInput。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift | 函数: processFrameInput(_), captureNewTouches(from:layout:consumedTouchIDs:), buildJoystickState(inputFrame:layout:consumedTouchIDs:), buildButtonStates(inputFrame:layout:previousButtonTouchIDs:consumedTouchIDs:), filteredInputFrame(from:excludingTouchIDs:)
// 修改后功能: 在 runtime 输入消费者阶段锁定摇杆/按钮触点，生成 VirtualControlsState，并把被消费触点从 gameplayInput 剥离。
@MainActor
final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    private var joystickTouchID: Int?
    private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]
    private(set) var currentState: VirtualControlsState = .disabled

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        // 1. 从 render surface 生成布局
        // 2. 从 touchesBegan 锁定摇杆/按钮触点
        // 3. 生成 joystick/button state
        // 4. 产出 consumedTouchIds
        // 5. 用 filteredInputFrame(...) 过滤 gameplayInput
    }
}
```

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift | 函数: filteredInputFrame(from:excludingTouchIDs:)
// 修改后功能: 保留 rawInput 不动，只把被虚拟控件消费的触点从 gameplayInput 的 touch 子状态中移除。
private func filteredInputFrame(
    from inputFrame: InputFrame,
    excludingTouchIDs consumedTouchIDs: Set<Int>
) -> InputFrame {
    guard !consumedTouchIDs.isEmpty else {
        return inputFrame
    }

    var filtered = inputFrame
    filtered.touch.activeTouches.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesBeganThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesMovedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesEndedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesCancelledThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    return filtered
}
```

变更说明：

- 摇杆和按钮都通过稳定 `touchID` 锁定，不会因为其他手指加入而漂移
- `consumedTouchIds` 不会回写到底层输入系统，而是在 runtime 管线里过滤 `gameplayInput`
- `rawInput` 仍然保留完整多点触摸

## 8. 新增 iOS 自绘 overlay 层，并在控制器装配阶段接入

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 8 之前没有独立的虚拟控件自绘层。
```

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, loadView()
// 修改前功能: iOS 控制器只绑定 render surface provider，没有接入虚拟控件系统或 overlay。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift | 函数: draw(_), drawJoystick(layout:), drawButtons(layout:), renderFrame(_:)
// 修改后功能: 使用独立 overlay view 自绘摇杆底座、摇杆帽和按钮反馈，不直接参与原始输入采集。
#if os(iOS)
import UIKit

@MainActor
final class VirtualControlsOverlayView: UIView {
    var state: VirtualControlsState = .disabled {
        didSet {
            let shouldHide = !state.isEnabled || state.layout == nil
            // 状态变更后重绘，不接管触摸
        }
    }
}

@MainActor
final class VirtualControlsRenderer: RuntimeFrameRenderer {
    private weak var overlayView: VirtualControlsOverlayView?

    func renderFrame(_ context: RuntimeFrameContext) {
        if context.renderSurface?.isVisible == true {
            overlayView?.state = context.virtualControls ?? .disabled
        } else {
            overlayView?.state = .disabled
        }
    }
}
#endif
```

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: 属性定义, loadView(), installVirtualControlsOverlay()
// 修改后功能: 在 iOS 侧装配 VirtualControlsSystem、VirtualControlsRenderer，并把 overlay 挂在 gameView 之上。
final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private let virtualControlsOverlayView = VirtualControlsOverlayView()
    private lazy var virtualControlsRenderer = VirtualControlsRenderer(overlayView: virtualControlsOverlayView)

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        runtime.addFrameRenderer(virtualControlsRenderer)
        installVirtualControlsOverlay()
    }

    private func installVirtualControlsOverlay() {
        virtualControlsOverlayView.translatesAutoresizingMaskIntoConstraints = false
        gameView.addSubview(virtualControlsOverlayView)
        NSLayoutConstraint.activate([
            virtualControlsOverlayView.leadingAnchor.constraint(equalTo: gameView.leadingAnchor),
            virtualControlsOverlayView.trailingAnchor.constraint(equalTo: gameView.trailingAnchor),
            virtualControlsOverlayView.topAnchor.constraint(equalTo: gameView.topAnchor),
            virtualControlsOverlayView.bottomAnchor.constraint(equalTo: gameView.bottomAnchor)
        ])
    }
}
```

变更说明：

- overlay 不接管触摸，仍然由 `iOSGameView` 负责原始输入采集
- 语义层和绘制层通过 `VirtualControlsState` 解耦
- `ViewController` 只负责装配，不承担虚拟控件判定逻辑

## 9. 本轮实际效果

阶段 8 完成后，iOS 虚拟控件链路已经变成：

```text
# 路径: 阶段8输入语义链路说明 | 函数: 不适用
# 功能说明: 下面是本轮改动后 iOS 触摸到虚拟控件语义与 overlay 的流向。
RawInputEvent.touch*
-> InputSystem.sampleFrame(consuming:)
-> RuntimeFrameContext.rawInput
-> VirtualControlsSystem.processFrameInput(&context)
-> context.virtualControls / context.gameplayInput
-> GameRuntime.updateEngine(with:)
-> VirtualControlsRenderer.renderFrame(_:)
-> VirtualControlsOverlayView.draw(_:)
```

## 10. 验证情况

```text
# 路径: 工作区命令验证 | 函数: xcodebuild, ReadLints, Stage8VirtualControlsSmokeMain
# 功能说明: 下面是本轮阶段 8 的实际验证结果。
1. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build 通过
2. xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build 通过
3. ReadLints 未发现本轮新增 lints
4. 额外执行了 stage8 runtime smoke，确认虚拟摇杆 / 按键会稳定锁定触点
5. 同一个 smoke 确认 consumedTouchIds 会把虚拟控件触点从 gameplayInput 中剥离
6. 同一个 smoke 确认未消费的自由触摸仍会保留在 gameplayInput 中
```

```text
# 路径: macOS 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 8 修改后，macOS 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
RegisterWithLaunchServices /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug/GameEngine_Ver_2.app
** BUILD SUCCEEDED **
```

```text
# 路径: iOS Simulator 构建输出 | 函数: xcodebuild
# 功能说明: 阶段 8 修改后，iOS Simulator 目标编译通过。
Validate /Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug-iphonesimulator/GameEngine_Ver_2.app
note: Disabling hardened runtime with ad-hoc codesigning. (in target 'GameEngine_Ver_2' from project 'GameEngine_Ver_2')
** BUILD SUCCEEDED **
```

```text
# 路径: 阶段8虚拟控件 smoke 输出 | 函数: VirtualControlsSystem.processFrameInput(_), GameRuntime.updateEngine(with:)
# 功能说明: 验证虚拟摇杆和按钮锁定触点后，gameplayInput 只保留未消费的自由触摸 99。
2026-04-09 21:11:56.422 stage8_virtual_controls_smoke[23857:99417945] [GameRuntime] kind=lifecycle event=started state=running focus=focused pauseReason=none frame=0 acceptingInput=true surface={logicalSize=(320.0,180.0) pixelSize=(640.0,360.0) scale=2.00 safeArea=(top=12.0,left=8.0,bottom=6.0,right=8.0) visible=true}
2026-04-09 21:11:56.422 stage8_virtual_controls_smoke[23857:99417945] [GameRuntime] kind=frame state=running focus=focused pauseReason=none frame=1 dt=16.67ms pendingEvents=3 input={keysDown=[] keysPressed=[] keysReleased=[] mouseDown=[] mousePressed=[] mouseReleased=[] pointer=nil pointerDelta=(0.0,0.0) scrollDelta=(0.0,0.0) activeTouches=3 touchesBegan=[#1:began@(131.7,80.6)Δ(0.0,0.0), #2:began@(247.7,109.7)Δ(0.0,0.0), #99:began@(160.0,57.6)Δ(0.0,0.0)] touchesMoved=[] touchesEnded=[] touchesCancelled=[]} virtualControls={joystick(active=true vector=(0.73,-0.22) magnitude=0.76) buttons=[primary(down=true pressed=true released=false),secondary(down=false pressed=false released=false)] consumedTouchIds=[1,2]}
frame=1 gameplayActive=[99] gameplayBegan=[99] gameplayEnded=[] consumed=[1, 2] joystick=(0.73,-0.22) primary(down=true,pressed=true,released=false) secondary(down=false)
frame=2 gameplayActive=[99] gameplayBegan=[] gameplayEnded=[] consumed=[1, 2] joystick=(0.91,-0.30) primary(down=true,pressed=false,released=false) secondary(down=false)
frame=3 gameplayActive=[99] gameplayBegan=[] gameplayEnded=[] consumed=[1, 2] joystick=(0.00,0.00) primary(down=false,pressed=false,released=true) secondary(down=false)
```

```text
# 路径: 阶段8验证修正说明 | 函数: VirtualControlsLayout.make(for:handedness:), VirtualControlsSystem.init(), buildButtonStates(inputFrame:layout:previousButtonTouchIDs:consumedTouchIDs:)
# 功能说明: 验证过程中先后修正了两个问题：1）VirtualControlsSystem 的默认初始化和按钮释放路径的编译问题；2）初版 secondary 按钮布局过于靠中且命中过大，会误吞自由触摸 99，最终通过收紧按钮簇偏移和 hitRadius 解决。
```

```text
# 路径: 临时验证文件清理 | 函数: 不适用
# 功能说明: stage8 smoke 期间临时创建了 .cursor/tmp/Stage8VirtualControlsSmokeMain.swift 和 .cursor/tmp/stage8_virtual_controls_smoke，只用于命令行验证；验证完成后均已删除，没有保留在项目最终改动中。
```

## 11. 本轮结果

- iOS 已经具备独立的虚拟摇杆 / 虚拟按键语义层
- 被虚拟控件消费的触点不会再进入 `gameplayInput`
- 自绘显示和输入语义已经分层，后续可以单独替换视觉表现
- 基础输入链路仍然保持平台无关，没有被虚拟控件逻辑污染
