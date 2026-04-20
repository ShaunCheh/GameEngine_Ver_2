# 20260420_160239_stage6_race_hud_contract_and_restart_overlay

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 6：新增最小 HUD 契约与 Overlay 重开按钮”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_160239` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码，以及本轮 `ReadLints` / `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本阶段完成的是：为赛车路径新增最小 `raceHUD` contract、重开按钮的 overlay 输入回传、`RacingGameEngine` 内部 world 重置能力，以及 iOS Metal overlay 上的 HUD 渲染链。
- 本阶段**没有**把 iOS 首发装配从 `CarPreviewEngine` 切到 `RacingGameEngine`；平台切换仍然留在阶段 7。

## 当前改动概览

```bash
# 文件路径: 阶段 6 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与阶段 6 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/EngineCore.swift
 M GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
 M GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/RaceHUDInputSystem.swift
?? GameEngine_Ver_2/Runtime/InputSemantics/RaceOverlayActions.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalPipeline.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalRenderer.swift
?? GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift
?? GameEngine_Ver_2/Shaders/RaceHUD.metal
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 6 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime" "GameEngine_Ver_2/Engine" "GameEngine_Ver_2/Platform/iOS" "GameEngine_Ver_2/Shaders"
# 功能说明: 下面是阶段 6 已跟踪文件的增量统计；新建文件需要结合上面的 git status 一起看。
 GameEngine_Ver_2/Engine/EngineCore.swift           | 13 ++++++++
 .../Engine/Racing/RacingGameEngine.swift           | 34 ++++++++++++++++++++-
 .../Engine/Racing/RacingSceneAssembler.swift       | 19 ++++++++++++
 .../Platform/iOS/iOSViewController.swift           | 16 ++++++++++
 GameEngine_Ver_2/Runtime/GameRuntime.swift         | 13 +++++++-
 .../Runtime/Rendering/RenderFrameSnapshot.swift    | 35 ++++++++++++++++++++++
 .../Runtime/RuntimeFramePipeline.swift             |  1 +
 7 files changed, 129 insertions(+), 2 deletions(-)
```

从当前 changes 看，这一阶段实际涉及 `7 个已跟踪文件修改 + 6 个新文件新增`。也就是说，这一轮不是只加一个 HUD renderer，而是把“HUD snapshot -> overlay input -> engine reset -> overlay render -> iOS 组合链”这整条闭环一次性接通。

## 1. `RenderFrameSnapshot.swift`：为赛车路径新增专用 `raceHUD` contract

阶段 5 结束时，`RenderFrameSnapshot` 只有：

- `clearColor`
- `camera`
- `meshInstances`
- `triangle`

赛车路径虽然已经有 `completedLaps / elapsedTime / showRestartButton` 这些 world 状态，但还没有一个 renderer-facing 的 HUD contract。也就是说，后面的 HUD renderer 和 HUD input 要么得去回读 engine/world，要么就会被迫把 HUD 状态塞回 `VirtualControlsState`，这都会破坏现有架构边界。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderFrameSnapshot
// 修改前功能: snapshot 只承载 3D scene contract 和 legacy triangle fallback，没有专用 HUD/overlay 载荷。
struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var triangle: RenderTrianglePrimitive? = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift
// 函数/作用域: RenderNormalizedRect / RenderRaceHUDRestartButton / RenderRaceHUDSnapshot / RenderFrameSnapshot
// 修改后功能: 为赛车路径新增最小且专用的 raceHUD contract，供 overlay 渲染与 overlay 输入系统共同消费。
struct RenderNormalizedRect: Equatable {
    var x: Float
    var y: Float
    var width: Float
    var height: Float
}

struct RenderRaceHUDRestartButton: Equatable {
    var normalizedSafeAreaFrame: RenderNormalizedRect
}

struct RenderRaceHUDSnapshot: Equatable {
    var currentLap: Int
    var targetLaps: Int
    var elapsedTime: TimeInterval
    var restartButton: RenderRaceHUDRestartButton? = nil
}

struct RenderFrameSnapshot: Equatable {
    var clearColor: RenderClearColor = .black
    var camera: RenderCamera3D? = nil
    var meshInstances: [RenderMeshInstance] = []
    var raceHUD: RenderRaceHUDSnapshot? = nil
    var triangle: RenderTrianglePrimitive? = nil
}
```

这里的关键点是：HUD 被定义成一组**专用且最小**的 renderer-facing 数据，而不是混进虚拟控件、也不是让 renderer 自己回读比赛世界。这样阶段 6 之后，HUD 的输入和渲染都可以只依赖 snapshot。

## 2. `RaceOverlayActions.swift` + `RuntimeFramePipeline.swift` + `EngineCore.swift` + `GameRuntime.swift`：打通 overlay 输入回传通道

阶段 5 结束时，runtime 到 engine 的高层输入只有两种：

- 原始/过滤后的 `InputFrame`
- `VirtualControlsState`

这足够表达左手方向和右手油门/刹车，但不适合表达“HUD 上的重开按钮被点击了”这种语义。因为重开按钮不是 gameplay axis，也不应该借 `VirtualControlsState` 偷带回去。

### 2.1 `RaceOverlayActions.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/RaceOverlayActions.swift
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: runtime 中没有独立的 overlay action contract。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/RaceOverlayActions.swift
// 函数/作用域: RaceOverlayActions
// 修改后功能: 引入高层 overlay action contract，把 restartRequested 从 HUD 输入层传回 engine。
struct RaceOverlayActions: Equatable {
    var restartRequested = false

    static let none = RaceOverlayActions()

    mutating func formUnion(_ other: RaceOverlayActions) {
        restartRequested = restartRequested || other.restartRequested
    }
}
```

### 2.2 `RuntimeFramePipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: RuntimeFrameContext
// 修改前功能: frame context 只能在 input consumer / renderer 之间传 raw/gameplay input、virtualControls 和 renderFrameSnapshot。
struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
// 函数/作用域: RuntimeFrameContext
// 修改后功能: 新增 raceOverlayActions 字段，供 HUD 输入系统在 engine update 前附加高层 overlay 语义。
struct RuntimeFrameContext {
    var frameIndex: UInt64
    var deltaTime: TimeInterval
    var rawInput: InputFrame
    var gameplayInput: InputFrame
    var renderSurface: RenderSurfaceSnapshot?
    var presentation: PresentationState? = nil
    var viewportLayout: ViewportLayout? = nil
    var renderFrameSnapshot: RenderFrameSnapshot? = nil
    var virtualControls: VirtualControlsState?
    var raceOverlayActions: RaceOverlayActions = .none
}
```

### 2.3 `EngineCore.swift` + `GameRuntime.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/EngineCore.swift
// 函数/作用域: VirtualControlsAwareEngineCore
// 修改前功能: engine 的高层输入协议只覆盖 virtualControls，没有 overlay action 扩展点。
protocol VirtualControlsAwareEngineCore: EngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState)
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: onFrame(deltaTime:) / updateEngine(with:)
// 修改前功能: runtime 只会把 gameplayInput 和 virtualControls 传给 engine。
var frameContext = RuntimeFrameContext(
    frameIndex: frameIndex,
    deltaTime: deltaTime,
    rawInput: rawInputFrame,
    gameplayInput: rawInputFrame,
    renderSurface: renderSurface,
    presentation: presentation,
    viewportLayout: viewportLayout,
    renderFrameSnapshot: nil,
    virtualControls: nil
)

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

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/EngineCore.swift
// 函数/作用域: RaceOverlayAwareEngineCore
// 修改后功能: 在 VirtualControlsAwareEngineCore 之上新增一层 overlay 输入协议，专门承载 restart 等 HUD 动作。
protocol RaceOverlayAwareEngineCore: VirtualControlsAwareEngineCore {
    func update(
        deltaTime: TimeInterval,
        input: InputFrame,
        virtualControls: VirtualControlsState,
        raceOverlayActions: RaceOverlayActions
    )
}
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: onFrame(deltaTime:) / updateEngine(with:)
// 修改后功能: runtime 在 frame context 中初始化 raceOverlayActions，并优先把 overlay actions 传给支持该协议的 engine。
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
    raceOverlayActions: .none
)

private func updateEngine(with context: RuntimeFrameContext) {
    if let engine = engine as? any RaceOverlayAwareEngineCore {
        engine.update(
            deltaTime: context.deltaTime,
            input: context.gameplayInput,
            virtualControls: context.virtualControls ?? .disabled,
            raceOverlayActions: context.raceOverlayActions
        )
        return
    }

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

这一组改动把“HUD 输入回传”正式变成 runtime 主链的一部分，而不是让 `iOSViewController` 或 renderer 直接去碰 engine/world。

## 3. `RaceHUDLayout.swift` + `RaceHUDInputSystem.swift`：用上一帧 HUD snapshot 做按钮 hit-test，并阻止点击穿透

阶段 6 计划里对输入链的要求有两个：

1. `RaceHUDInputSystem` 要用**上一帧 HUD snapshot 的按钮布局**做 hit-test
2. Overlay 点击不能穿透到 gameplay input

这意味着不能只在 renderer 里“画一个按钮”，还必须有一层共享布局解析和输入消费逻辑。

### 3.1 `RaceHUDLayout.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: HUD 没有共享的布局解析层，renderer 与 input system 无法共用同一套 restart button frame。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift
// 函数/作用域: RaceHUDResolvedLayout / RaceHUDLayoutResolver.resolve(hud:presentation:)
// 修改后功能: 把 safe-area 内的 HUD 几何布局统一收口，供 Metal HUD renderer 和 HUD 输入系统复用。
struct RaceHUDResolvedLayout: Equatable {
    var safeAreaFrame: CGRect
    var lapPanelFrame: CGRect
    var timePanelFrame: CGRect
    var restartButtonFrame: CGRect?
}

enum RaceHUDLayoutResolver {
    static func resolve(
        hud: RenderRaceHUDSnapshot,
        presentation: PresentationState
    ) -> RaceHUDResolvedLayout? {
        let safeAreaFrame = makeSafeAreaFrame(from: presentation)
        // ... 根据 safeAreaFrame 统一解出 lap/time panel，以及 normalized restart button frame ...
    }
}
```

这层的价值在于：HUD 渲染和 HUD 输入都从同一份 `RenderRaceHUDSnapshot` 和同一套 `PresentationState` 推导按钮位置，不会出现“看起来在一个地方，点起来却在另一个地方”的双份布局问题。

### 3.2 `RaceHUDInputSystem.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/RaceHUDInputSystem.swift
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: runtime 不存在专门消费 raceHUD 的 input consumer；restart button 无法回传，也无法阻止点击穿透。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/RaceHUDInputSystem.swift
// 函数/作用域: processFrameInput(_:) / renderFrame(_:) / filteredInputFrame(...)
// 修改后功能: 使用上一帧 raceHUD snapshot 的 restartButtonFrame 做 hit-test，产出 restartRequested，并从 gameplayInput 中滤掉已消费触摸。
@MainActor
final class RaceHUDInputSystem: RuntimeFrameInputConsumer, RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    private var previousRaceHUD: RenderRaceHUDSnapshot?
    private var capturedTouchIDs: Set<Int> = []

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        var actions = RaceOverlayActions.none
        var consumedTouchIDs = persistedConsumedTouchIDs(in: context.gameplayInput)

        if let previousRaceHUD,
           let presentation = context.presentation,
           let layout = RaceHUDLayoutResolver.resolve(hud: previousRaceHUD, presentation: presentation),
           let restartButtonFrame = layout.restartButtonFrame {
            for touch in context.gameplayInput.touchesBeganThisFrame.sorted(by: { $0.id < $1.id }) {
                guard restartButtonFrame.contains(touch.location) else {
                    continue
                }

                capturedTouchIDs.insert(touch.id)
                consumedTouchIDs.insert(touch.id)
                actions.restartRequested = true
            }
        }

        pruneCapturedTouches(using: context.gameplayInput)
        context.raceOverlayActions.formUnion(actions)
        context.gameplayInput = filteredInputFrame(
            from: context.gameplayInput,
            excludingTouchIDs: consumedTouchIDs
        )
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        previousRaceHUD = context.renderFrameSnapshot?.raceHUD
    }
}
```

这里有两个阶段6的关键点都落在这一个系统里：

- **上一帧 snapshot hit-test**：`renderFrame(_:)` 先缓存 `previousRaceHUD`，下一帧 `processFrameInput(_:)` 再拿这份 snapshot 去做按钮 hit-test。
- **不穿透**：命中的触摸会被加入 `consumedTouchIDs`，然后通过 `filteredInputFrame(...)` 从 `gameplayInput` 中移除，所以不会再传到 `RacingGameEngine` 的 gameplay 输入链。

## 4. `RacingGameEngine.swift` + `RacingSceneAssembler.swift`：接住 restart 动作，并把 HUD 语义装配回 snapshot

有了 `raceOverlayActions` 之后，还需要两件事：

1. `RacingGameEngine` 真正接住 `restartRequested` 并在 engine 内重建 `RaceWorld`
2. `RacingSceneAssembler` 把阶段 5 的 `currentLap / targetLaps / elapsedTime / showRestartButton` 转成正式的 `raceHUD` snapshot

### 4.1 `RacingGameEngine.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: class RacingGameEngine / update(deltaTime:input:virtualControls:)
// 修改前功能: engine 只接收 virtualControls，不接收 overlay actions，也没有 world reset 入口。
final class RacingGameEngine: RenderableEngineCore, VirtualControlsAwareEngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        let context = RacingSystemContext(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls
        )
        for system in systems {
            system.update(world: &world, context: context)
        }
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift
// 函数/作用域: class RacingGameEngine / update(deltaTime:input:virtualControls:raceOverlayActions:) / makeResetWorld(from:)
// 修改后功能: engine 升级为 RaceOverlayAwareEngineCore；收到 restartRequested 时在 engine 内重建 RaceWorld，而不是重启 GameRuntime。
final class RacingGameEngine: RenderableEngineCore, RaceOverlayAwareEngineCore {
    func update(deltaTime: TimeInterval, input: InputFrame, virtualControls: VirtualControlsState) {
        update(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls,
            raceOverlayActions: .none
        )
    }

    func update(
        deltaTime: TimeInterval,
        input: InputFrame,
        virtualControls: VirtualControlsState,
        raceOverlayActions: RaceOverlayActions
    ) {
        if raceOverlayActions.restartRequested {
            world = Self.makeResetWorld(from: world)
        }

        let context = RacingSystemContext(
            deltaTime: deltaTime,
            input: input,
            virtualControls: virtualControls
        )
        for system in systems {
            system.update(world: &world, context: context)
        }
    }

    private static func makeResetWorld(from existingWorld: RaceWorld) -> RaceWorld {
        var playerCar = PlayerCarState()
        playerCar.assetID = existingWorld.playerCar.assetID

        var session = RaceSessionState()
        session.targetLaps = existingWorld.session.targetLaps

        return RaceWorld(
            playerCar: playerCar,
            track: existingWorld.track,
            session: session
        )
    }
}
```

这里的根因处理是：**重开属于 engine 内部 world 重建，而不是 runtime 生命周期重启**。这样阶段 6 之后，HUD/按钮是玩法的一部分，不会因为重开而把整个 app/runtime 链条打断。

### 4.2 `RacingSceneAssembler.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:)
// 修改前功能: assembler 只输出 clearColor / camera / meshInstances / triangle，不包含 HUD 语义。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        // ... 赛道与玩家车 mesh instances ...
    ],
    triangle: nil
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift
// 函数/作用域: makeRenderFrameSnapshot(from:) / raceHUDSnapshot(from:)
// 修改后功能: assembler 正式把 currentLap / targetLaps / elapsedTime / restartButton 组装进 raceHUD snapshot。
return RenderFrameSnapshot(
    clearColor: clearColor,
    camera: camera,
    meshInstances: [
        // ... 赛道与玩家车 mesh instances ...
    ],
    raceHUD: raceHUDSnapshot(from: world),
    triangle: nil
)

private func raceHUDSnapshot(from world: RaceWorld) -> RenderRaceHUDSnapshot {
    RenderRaceHUDSnapshot(
        currentLap: world.session.currentLap,
        targetLaps: world.session.targetLaps,
        elapsedTime: world.session.elapsedTime,
        restartButton: world.hud.showRestartButton
            ? RenderRaceHUDRestartButton(
                normalizedSafeAreaFrame: RenderNormalizedRect(
                    x: 0.33,
                    y: 0.30,
                    width: 0.34,
                    height: 0.11
                )
            )
            : nil
    )
}
```

到这里，HUD 语义已经正式进入 `RenderFrameSnapshot` 主链，而不是停留在 engine/world 私有状态里。

## 5. `RaceHUDMetalRenderer.swift` + `RaceHUDMetalPipeline.swift` + `RaceHUD.metal`：新增专用 Metal overlay HUD 渲染链

阶段 6 计划里明确要求新增：

- `RaceHUDMetalRenderer.swift`
- 专用 HUD Metal 渲染路径

而不是让 `SceneMetalRenderer` 去兼做 2D HUD，也不是复用 `VirtualControlsMetalPipeline` 把 HUD 硬塞进去。

### 5.1 `RaceHUDMetalRenderer.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalRenderer.swift
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: iOS Metal overlay 链路里没有专门消费 raceHUD snapshot 的 renderer。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalRenderer.swift
// 函数/作用域: renderFrame(_:) / encodePendingFrame(matching:into:)
// 修改后功能: 按照现有 MetalComposableRenderer 约束缓存 raceHUD snapshot，并在 CombinedMetalFrameDrawer 主 pass 中编码 HUD overlay。
@MainActor
final class RaceHUDMetalRenderer: MetalComposableRenderer {
    private struct PendingRaceHUDMetalFrame {
        var frameIndex: UInt64
        var hud: RenderRaceHUDSnapshot
    }

    private let raceHUDMetalPipeline: RaceHUDMetalPipeline
    private var pendingFrame: PendingRaceHUDMetalFrame?

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let hud = context.renderFrameSnapshot?.raceHUD else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingRaceHUDMetalFrame(
            frameIndex: context.frameIndex,
            hud: hud
        )
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex else {
            return
        }

        raceHUDMetalPipeline.encode(
            hud: pendingFrame.hud,
            presentation: envelope.presentation,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

### 5.2 `RaceHUDMetalPipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalPipeline.swift
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: 没有专门的 HUD Metal pipeline；lap/time/restart 还没有 encode-only 的 GPU 绘制实现。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalPipeline.swift
// 函数/作用域: RaceHUDMetalPipeline.encode(...) / encodeRoundedRect(...) / encodeText(...) / encodeGlyph(...)
// 修改后功能: 为最小 raceHUD contract 新增专用 Metal encode 逻辑，绘制 lap panel、time panel 和 restart button。
@MainActor
final class RaceHUDMetalPipeline {
    private enum ShaderFunctionName {
        static let roundedRectVertex = "raceHUDRoundedRectVertexMain"
        static let roundedRectFragment = "raceHUDRoundedRectFragmentMain"
        static let glyphVertex = "raceHUDGlyphVertexMain"
        static let glyphFragment = "raceHUDGlyphFragmentMain"
    }

    func encode(
        hud: RenderRaceHUDSnapshot,
        presentation: PresentationState,
        colorPixelFormat: MTLPixelFormat,
        depthStencilPixelFormat: MTLPixelFormat,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let layout = RaceHUDLayoutResolver.resolve(hud: hud, presentation: presentation),
              let viewport = fullSurfaceViewport(from: presentation),
              let scissorRect = fullSurfaceScissorRect(from: presentation) else {
            return
        }

        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        encoder.setDepthStencilState(overlayDepthStencilState)

        encodeRoundedRect(/* lap panel */)
        encodeRoundedRect(/* time panel */)
        encodeText(
            text: "\(max(hud.currentLap, 1))/\(max(hud.targetLaps, 1))",
            in: layout.lapPanelFrame,
            color: rgba(0.96, 0.97, 0.99, 0.96),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )
        encodeText(
            text: formattedElapsedTime(hud.elapsedTime),
            in: layout.timePanelFrame,
            color: rgba(0.96, 0.97, 0.99, 0.96),
            presentation: presentation,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat,
            into: encoder
        )

        if let restartButtonFrame = layout.restartButtonFrame {
            encodeRoundedRect(/* restart button */)
            encodeText(text: "RESTART", in: restartButtonFrame, /* ... */ into: encoder)
        }
    }
}
```

这一步没有偷用 `SceneMetalRenderer`，也没有把 HUD 塞进 `VirtualControlsMetalPipeline`。HUD 继续走现有 `MetalComposableRenderer -> CombinedMetalFrameDrawer` 的 encode-only 规则，所以 onscreen presenter 依然只有一条。

### 5.3 `RaceHUD.metal`

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/RaceHUD.metal
// 函数/作用域: 新文件（阶段 6 前不存在）
// 修改前功能: HUD 没有独立的 shader 库；lap/time/restart 的图元与 glyph 都还不存在。
// 无此文件。
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/RaceHUD.metal
// 函数/作用域: raceHUDRoundedRectVertexMain / raceHUDRoundedRectFragmentMain / raceHUDGlyphVertexMain / raceHUDGlyphFragmentMain
// 修改后功能: 新增 HUD 专用 rounded-rect 与 glyph shader，支持 panel / restart button 背板，以及数字、斜杠、冒号、RESTART 字样。
struct RaceHUDRoundedRectUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float4 fillColor;
    float cornerRadiusPoints;
    float3 padding;
};

struct RaceHUDGlyphUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float4 color;
    uint glyphKind;
    float strokeHalfWidth;
    float2 padding;
};

vertex RaceHUDRasterizerData raceHUDRoundedRectVertexMain(/* ... */) {
    // ... 以下省略无关细节 ...
}

fragment float4 raceHUDRoundedRectFragmentMain(/* ... */) {
    // ... 以下省略无关细节 ...
}

static float glyphDistance(float2 point, uint glyphKind) {
    switch (glyphKind) {
        case 0u: // 0
        case 1u: // 1
        case 10u: // slash
        case 11u: // colon
        case 13u: // A
        case 17u: // T
            // ... 通过分段线段 / 圆点组合字符轮廓 ...
        default:
            return 10.0;
    }
}

fragment float4 raceHUDGlyphFragmentMain(/* ... */) {
    // ... 以下省略无关细节 ...
}
```

这一步的设计取向很明确：第一版 HUD 不引入字体系统、不接 UIKit 文本控件，而是沿用当前 overlay shader 路子，在 GPU 上直接画最小需要的字符集。

## 6. `iOSViewController.swift`：把 HUD 输入与 HUD Metal renderer 挂进现有组合链，但不切换首发 engine

阶段 6 计划要求：

- `RaceHUDMetalRenderer` 作为 `combinedMetalOverlayRenderers` 的新增成员
- 但**不提前**做阶段 7 的 engine 装配切换

所以这一轮只改 iOS 的组合链，不改 `makeEngineCore()` 仍然返回 `CarPreviewEngine` 这件事。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: combinedMetalOverlayRenderers / loadView()
// 修改前功能: iOS overlay 组合链里只有 VirtualControls；runtime 里也没有 RaceHUDInputSystem。
private let virtualControlsSystem = VirtualControlsSystem()

private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    return renderers
}()

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    // ... 以下省略无关代码 ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: raceHUDInputSystem / raceHUDMetalRenderer / combinedMetalOverlayRenderers / loadView()
// 修改后功能: iOS 组合层正式把 RaceHUDInputSystem 和 RaceHUDMetalRenderer 接入现有 runtime + combined drawer 链，但 makeEngineCore() 仍保持 preview 路径不动。
private let virtualControlsSystem = VirtualControlsSystem()
private let raceHUDInputSystem = RaceHUDInputSystem()

private lazy var raceHUDMetalRenderer: RaceHUDMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }
    return RaceHUDMetalRenderer(device: device)
}()

private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    if let raceHUDMetalRenderer {
        renderers.append(raceHUDMetalRenderer)
    }
    return renderers
}()

override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    runtime.addFrameInputConsumer(raceHUDInputSystem)
    runtime.addFrameRenderer(raceHUDInputSystem)
    // ... 继续保留 scene renderer / virtual controls / combined frame drawer 组装 ...
    if let raceHUDMetalRenderer {
        runtime.addFrameRenderer(raceHUDMetalRenderer)
    }
}
```

这里要注意两点：

1. `RaceHUDInputSystem` 同时被挂成 input consumer 和 frame renderer，是为了先缓存上一帧的 `raceHUD` snapshot，再在下一帧输入阶段用它做 hit-test。
2. `makeEngineCore()` 没动，所以阶段 6 结束后 iOS 还不会默认跑 `RacingGameEngine`；这一点严格保持了计划边界。

## 验证结果

```bash
# 文件路径: 阶段 6 修改后的验证命令与结果摘要
# 函数/命令: ReadLints + xcodebuild
# 功能说明: 下面是本轮实际执行过的验证命令与结果结论。
ReadLints(paths=[
  "GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift",
  "GameEngine_Ver_2/Runtime/InputSemantics/RaceOverlayActions.swift",
  "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift",
  "GameEngine_Ver_2/Engine/EngineCore.swift",
  "GameEngine_Ver_2/Runtime/GameRuntime.swift",
  "GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift",
  "GameEngine_Ver_2/Runtime/InputSemantics/RaceHUDInputSystem.swift",
  "GameEngine_Ver_2/Engine/Racing/RacingGameEngine.swift",
  "GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift",
  "GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalRenderer.swift",
  "GameEngine_Ver_2/Runtime/Rendering/Metal/RaceHUDMetalPipeline.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift",
  "GameEngine_Ver_2/Shaders/RaceHUD.metal"
])
# 结果: No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 结果: Build succeeded

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 结果: Build succeeded
```

构建日志中仍然可以看到已有 warning：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `AppIntents` metadata extraction warning

这些 warning 在本阶段之前就已存在，不是这次阶段 6 引入的新问题。本轮新增的 `raceHUD` contract、HUD input、HUD renderer、HUD shader 没有带来新的编译 warning。

## 本阶段交付边界回看

- 已完成：最小 `raceHUD` contract、restart button overlay action 回传、engine 内 `RaceWorld` 重置能力、HUD Metal overlay renderer/pipeline/shader、iOS 组合链接入。
- 明确未做：阶段 7 的 iOS 首发装配切换，以及切换后的真机/模拟器可玩回归。
- 本轮没有提交；只是把阶段 6 的实际代码改动如实记录为 markdown。
