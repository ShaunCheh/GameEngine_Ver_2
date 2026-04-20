# 20260420_143343_stage3_virtual_controls_named_analog_sliders

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案4单车赛车_4ed3b5b0.plan.md` 的“阶段 3：把 iOS 虚拟控件从‘摇杆+按钮’升级成‘三个模拟滑块’”实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_143343` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码，以及本轮 `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本阶段完成的是：把虚拟控件正式提升为“命名模拟轴 contract”，并让 Metal / UIView 两条 overlay 路径都能绘制三条 slider 的槽与 thumb，同时把赛车输入映射与 runtime 日志切到这套新 contract。
- 本阶段**没有**切换 `iOSViewController.swift` 的装配模式；`.metal` 仍然是默认交付路径，`UIView` fallback 只是保持 compile-clean。
- 本阶段**没有**实现阶段 4 的车辆动力学、赛道投影推进、正式可玩闭环；它只是把阶段 4 需要的输入语义提前稳定下来。

## 当前改动概览

```bash
# 文件路径: 阶段 3 最终相关文件状态（生成本记录前）
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与阶段 3 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
 M GameEngine_Ver_2/Shaders/VirtualControls.metal
```

```bash
# 文件路径: 已跟踪文件差异统计（阶段 3 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift" "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift" "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift" "GameEngine_Ver_2/Shaders/VirtualControls.metal" "GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift" "GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift"
# 功能说明: 下面是阶段 3 已跟踪文件的增量统计。
 .../Racing/Systems/VehicleInputMappingSystem.swift |  14 +-
 .../iOS/UIViewVirtualControlsOverlayView.swift     |  92 +++---
 GameEngine_Ver_2/Runtime/GameRuntime.swift         |  36 ++-
 .../InputSemantics/VirtualControlsLayout.swift     | 330 ++++++++++++++++-----
 .../InputSemantics/VirtualControlsState.swift      |  84 ++++--
 .../InputSemantics/VirtualControlsSystem.swift     | 184 ++++++------
 .../Metal/VirtualControlsMetalPipeline.swift       | 255 ++++++++++++----
 GameEngine_Ver_2/Shaders/VirtualControls.metal     |  48 +++
 8 files changed, 728 insertions(+), 315 deletions(-)
```

## 1. `VirtualControlsState.swift` + `VirtualControlsLayout.swift`：把输入 contract 从“摇杆 + 两按钮”升级成“命名模拟轴”

阶段 2 的 `VehicleInputMappingSystem` 还在读 `joystick.normalizedVector.dx` 和 `buttonState(.primary/.secondary)`。这意味着虚拟控件在语义层仍是“一个二维摇杆 + 两个离散按钮”，不适合后面要做的 `steering / throttle / brake` 三条独立模拟轴。

### 1.1 `VirtualControlsState.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
// 函数/作用域: VirtualJoystickState / VirtualControlsState.idle(layout:)
// 修改前功能: 输入状态以 joystick + buttons 为核心，语义天然偏向“移动摇杆 + 两个动作按钮”。
import CoreGraphics
import Foundation

struct VirtualJoystickState: Equatable {
    var touchID: Int?
    var knobPosition: CGPoint = .zero
    var displacement: CGVector = .zero
    var normalizedVector: CGVector = .zero
    var magnitude: CGFloat = 0
    var isActive = false

    static let inactive = VirtualJoystickState()
}

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var layout: VirtualControlsLayout?
    var joystick: VirtualJoystickState = .inactive
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = defaultButtons()
    var consumedTouchIds: Set<Int> = []

    var isAnyControlActive: Bool {
        joystick.isActive || buttons.values.contains(where: { $0.isPressed })
    }

    static func idle(layout: VirtualControlsLayout) -> VirtualControlsState {
        VirtualControlsState(
            isEnabled: true,
            layout: layout,
            joystick: VirtualJoystickState(
                touchID: nil,
                knobPosition: layout.joystickBaseCenter,
                displacement: .zero,
                normalizedVector: .zero,
                magnitude: 0,
                isActive: false
            ),
            buttons: defaultButtons(),
            consumedTouchIds: []
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsState.swift
// 函数/作用域: VirtualAxisSliderState / VirtualControlsState.axisState(for:) / axisValue(for:) / idle(layout:)
// 修改后功能: 输入状态正式切到“命名模拟轴 + 可选按钮”，每条轴都持有 touchID、value、thumbCenter 和本帧 pressed/released 信息。
import CoreGraphics
import Foundation

struct VirtualAxisSliderState: Equatable {
    var kind: VirtualAxisKind
    var touchID: Int?
    var value: CGFloat = 0
    var thumbCenter: CGPoint = .zero
    var isActive = false
    var pressedThisFrame = false
    var releasedThisFrame = false
}

struct VirtualControlsState: Equatable {
    var isEnabled = false
    var layout: VirtualControlsLayout?
    var axes: [VirtualAxisKind: VirtualAxisSliderState] = [:]
    var buttons: [VirtualControlButtonKind: VirtualControlButtonState] = [:]
    var consumedTouchIds: Set<Int> = []

    var isAnyControlActive: Bool {
        axes.values.contains(where: { $0.isActive })
            || buttons.values.contains(where: { $0.isPressed })
    }

    func axisState(for kind: VirtualAxisKind) -> VirtualAxisSliderState { /* ... */ }
    func axisValue(for kind: VirtualAxisKind) -> CGFloat { /* ... */ }

    static func idle(layout: VirtualControlsLayout) -> VirtualControlsState {
        VirtualControlsState(
            isEnabled: true,
            layout: layout,
            axes: defaultAxes(for: layout),
            buttons: defaultButtons(for: layout),
            consumedTouchIds: []
        )
    }
}
```

### 1.2 `VirtualControlsLayout.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数/作用域: VirtualControlsLayout / make(...)
// 修改前功能: 布局模型围绕 joystick base / knob / activationFrame 和两个圆按钮展开。
import CoreGraphics
import Foundation

struct VirtualControlsLayout: Equatable {
    var handedness: VirtualControlsHandedness
    var joystickBaseCenter: CGPoint
    var joystickBaseRadius: CGFloat
    var joystickKnobRadius: CGFloat
    var joystickActivationFrame: CGRect
    var buttonLayouts: [VirtualControlButtonLayout]

    static func make(/* ... */) -> VirtualControlsLayout? {
        // ... 计算左侧摇杆基座与右侧 primary / secondary 两个圆按钮 ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数/作用域: VirtualAxisKind / VirtualAxisOrientation / VirtualAxisSliderLayout / VirtualControlsLayout.make(...)
// 修改后功能: 布局模型升级成“命名轴 slider + 可选按钮”；当前正式布局是左侧水平 steering，右侧两条垂直 throttle / brake。
import CoreGraphics
import Foundation

enum VirtualAxisKind: String, CaseIterable, Hashable {
    case steering
    case throttle
    case brake

    var neutralValue: CGFloat { 0 }
    var valueRange: ClosedRange<CGFloat> {
        switch self {
        case .steering:
            return -1...1
        case .throttle, .brake:
            return 0...1
        }
    }
}

enum VirtualAxisOrientation: String, Equatable {
    case horizontal
    case vertical
}

struct VirtualAxisSliderLayout: Equatable {
    var kind: VirtualAxisKind
    var orientation: VirtualAxisOrientation
    var slotFrame: CGRect
    var activationFrame: CGRect
    var thumbRadius: CGFloat
    var neutralValue: CGFloat
    var valueRange: ClosedRange<CGFloat>

    func value(for location: CGPoint) -> CGFloat { /* ... */ }
    func thumbCenter(for value: CGFloat) -> CGPoint { /* ... */ }
    func activeFillFrame(for value: CGFloat) -> CGRect? { /* ... */ }
}

struct VirtualControlsLayout: Equatable {
    var handedness: VirtualControlsHandedness
    var axisSliderLayouts: [VirtualAxisSliderLayout]
    var buttonLayouts: [VirtualControlButtonLayout]

    static func make(/* ... */) -> VirtualControlsLayout? {
        // ... 计算 steering 的水平槽 ...
        // ... 计算 throttle / brake 的右侧双竖槽与 activationFrame ...
        return VirtualControlsLayout(
            handedness: handedness,
            axisSliderLayouts: [
                /* steering */,
                /* throttle */,
                /* brake */
            ],
            buttonLayouts: []
        )
    }
}
```

变更说明：

- `buttonLayouts` 没有被删除，只是当前第一版正式布局里返回空数组，保留“命名模拟轴 + 可选按钮”的扩展空间。
- `steering` 的取值区间是 `[-1, 1]`，`throttle` / `brake` 都是 `[0, 1]`，和阶段 3 计划一致。
- 当前布局结果已经不再表达“摇杆基座中心”这种旧语义，而是直接表达 slider 的槽、激活区、thumb 半径和数值区间。

## 2. `VirtualControlsSystem.swift` + `VehicleInputMappingSystem.swift` + `GameRuntime.swift`：触摸解析、赛车输入映射和日志一起切到新 contract

仅仅把 `State` / `Layout` 改了还不够，如果 `VirtualControlsSystem` 仍然按 joystick 方式抓 touch、`VehicleInputMappingSystem` 仍然读旧字段、`GameRuntime` 仍然打印 joystick 日志，那阶段 3 其实没有真正闭环。

### 2.1 `VirtualControlsSystem.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: Configuration / joystickTouchID / captureJoystickTouchIfNeeded / buildJoystickState
// 修改前功能: 系统只会跟踪一个 joystick touch，再配两个 button touch，输出的是摇杆位移与按钮按下状态。
import CoreGraphics
import Foundation

final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var joystickDeadZoneRatio: CGFloat = 0.22
    }

    private var joystickTouchID: Int?
    private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        // ...
        let joystickState = buildJoystickState(
            inputFrame: context.rawInput,
            layout: layout,
            consumedTouchIDs: &consumedTouchIDs
        )
        // ...
        state.joystick = joystickState
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数/作用域: Configuration / axisTouchIDs / captureAxisTouchIfNeeded / buildAxisStates / adjustedValue(_:for:)
// 修改后功能: 系统改为按 axis 独立跟踪 touch，允许 steering / throttle / brake 多指并发，并对 steering 单独应用 dead zone。
import CoreGraphics
import Foundation

final class VirtualControlsSystem: RuntimeFrameInputConsumer {
    struct Configuration {
        var handedness: VirtualControlsHandedness = .leftMovementRightActions
        var steeringDeadZoneRatio: CGFloat = 0.12
    }

    private var axisTouchIDs: [VirtualAxisKind: Int] = [:]
    private var buttonTouchIDs: [VirtualControlButtonKind: Int] = [:]

    func processFrameInput(_ context: inout RuntimeFrameContext) {
        // ...
        let previousAxisTouchIDs = axisTouchIDs
        let axisStates = buildAxisStates(
            inputFrame: context.rawInput,
            layout: layout,
            previousAxisTouchIDs: previousAxisTouchIDs,
            consumedTouchIDs: &consumedTouchIDs
        )
        // ...
        state.axes = axisStates
    }

    private func captureAxisTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
        // ... 逐条 axis 检查 activationFrame ...
    }

    private func buildAxisStates(/* ... */) -> [VirtualAxisKind: VirtualAxisSliderState] {
        // ... 逐条 axis 解析 value / thumbCenter / pressedThisFrame / releasedThisFrame ...
    }

    private func adjustedValue(_ rawValue: CGFloat, for axisKind: VirtualAxisKind) -> CGFloat {
        // ... steering 走 dead zone，throttle / brake 直接透传 ...
    }
}
```

### 2.2 `VehicleInputMappingSystem.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift
// 函数/作用域: controlAxes(from virtualControls:)
// 修改前功能: 赛车输入映射仍然从 joystick.x 取 steering，从 primary / secondary 按钮取 throttle / brake。
private func controlAxes(from virtualControls: VirtualControlsState) -> RacingControlAxes {
    guard virtualControls.isEnabled else {
        return RacingControlAxes()
    }

    return RacingControlAxes(
        steering: Float(virtualControls.joystick.normalizedVector.dx),
        throttle: virtualControls.buttonState(for: .primary).isPressed ? 1 : 0,
        brake: virtualControls.buttonState(for: .secondary).isPressed ? 1 : 0
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/Racing/Systems/VehicleInputMappingSystem.swift
// 函数/作用域: update(world:context:) / controlAxes(from virtualControls:)
// 修改后功能: 赛车输入映射正式改为直接读取 steering / throttle / brake 三条 axis；同时 steering 是否由虚拟控件接管，也改成看 `axisState(.steering).isActive`。
func update(world: inout RaceWorld, context: RacingSystemContext) {
    let keyboardAxes = controlAxes(from: context.input)
    let virtualAxes = controlAxes(from: context.virtualControls)

    let virtualSteeringState = context.virtualControls.axisState(for: .steering)
    let steering = virtualSteeringState.isActive
        ? virtualAxes.steering
        : keyboardAxes.steering
    let throttle = max(keyboardAxes.throttle, virtualAxes.throttle)
    let brake = max(keyboardAxes.brake, virtualAxes.brake)

    world.playerCar.steeringInput = clamped(steering, min: -1, max: 1)
    world.playerCar.throttleInput = clamped(throttle, min: 0, max: 1)
    world.playerCar.brakeInput = clamped(brake, min: 0, max: 1)
}

private func controlAxes(from virtualControls: VirtualControlsState) -> RacingControlAxes {
    RacingControlAxes(
        steering: Float(virtualControls.axisValue(for: .steering)),
        throttle: Float(virtualControls.axisValue(for: .throttle)),
        brake: Float(virtualControls.axisValue(for: .brake))
    )
}
```

### 2.3 `GameRuntime.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: hasVirtualControlsChanges(_:) / virtualControlsSummary(_:)
// 修改前功能: runtime 日志还是围绕 joystick 向量和 button down/pressed/released 输出。
private func hasVirtualControlsChanges(_ virtualControls: VirtualControlsState?) -> Bool {
    guard let virtualControls, virtualControls.isEnabled else {
        return false
    }

    if virtualControls.joystick.isActive {
        return true
    }

    return virtualControls.buttons.values.contains(where: { button in
        button.isPressed || button.pressedThisFrame || button.releasedThisFrame
    })
}

private func virtualControlsSummary(_ virtualControls: VirtualControlsState?) -> String? {
    let joystick = virtualControls.joystick
    let joystickSummary = String(
        format: "joystick(active=%@ vector=(%.2f,%.2f) magnitude=%.2f)",
        joystick.isActive.description,
        joystick.normalizedVector.dx,
        joystick.normalizedVector.dy,
        joystick.magnitude
    )
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数/作用域: hasVirtualControlsChanges(_:) / virtualControlsSummary(_:)
// 修改后功能: runtime 日志正式切到 axis contract，日志字符串从 joystick(...) 变成 axes=[steering/throttle/brake]。
private func hasVirtualControlsChanges(_ virtualControls: VirtualControlsState?) -> Bool {
    guard let virtualControls, virtualControls.isEnabled else {
        return false
    }

    if virtualControls.axes.values.contains(where: { axisState in
        axisState.isActive || axisState.pressedThisFrame || axisState.releasedThisFrame
    }) {
        return true
    }

    return virtualControls.buttons.values.contains(where: { button in
        button.isPressed || button.pressedThisFrame || button.releasedThisFrame
    })
}

private func virtualControlsSummary(_ virtualControls: VirtualControlsState?) -> String? {
    let axisSummary = VirtualAxisKind.allCases.map { kind in
        let state = virtualControls.axisState(for: kind)
        return String(
            format: "%@(active=%@ value=%.2f)",
            kind.rawValue,
            state.isActive.description,
            state.value
        )
    }
    .joined(separator: ",")

    return "axes=[\(axisSummary)] buttons=[\(buttonSummary)] consumedTouchIds=[\(consumedTouchIDs)]"
}
```

变更说明：

- `consumedTouchIds` 过滤机制保留了下来，没有因为 slider 化而丢失“左右手并发触摸”的输入隔离。
- `throttle` 和 `brake` 在 `VirtualControlsSystem` 与 `VehicleInputMappingSystem` 两层都允许同时存在；真正如何合成，仍留给后续 `VehicleDynamicsSystem`。
- 日志 contract 已经跟着切换，所以后面调试阶段 4 的车辆运动时，可以直接从 runtime 日志里看到三条轴的实时值。

## 3. `VirtualControlsMetalPipeline.swift` + `VirtualControls.metal` + `UIViewVirtualControlsOverlayView.swift`：双路径渲染都升级到 slider 形态

阶段 3 计划明确要求 `.metal` 作为首个交付路径，但同时要求 `UIView` fallback 至少 compile-clean。本轮实际改动正是两条路径一起跟着新 contract 改形态。

### 3.1 `VirtualControlsMetalPipeline.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: encode(...) / joystickBasePrimitive / joystickKnobPrimitive
// 修改前功能: Metal overlay 只会画摇杆基座、摇杆 knob、圆按钮和 A/B glyph。
func encode(
    virtualControls: VirtualControlsState,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    // ...
    encodeCircle(primitive: joystickBasePrimitive(layout: layout), /* ... */)
    encodeCircle(primitive: joystickKnobPrimitive(virtualControls: virtualControls, layout: layout), /* ... */)

    for buttonLayout in layout.buttonLayouts {
        let buttonState = virtualControls.buttonState(for: buttonLayout.kind)
        encodeCircle(primitive: buttonPrimitive(buttonLayout: buttonLayout, buttonState: buttonState), /* ... */)
        encodeGlyph(kind: glyphKind(for: buttonLayout.kind), /* ... */)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: VirtualControlsRoundedRectUniforms / encode(...) / encodeRoundedRect(...) / slotPrimitive / axisFillPrimitive / axisThumbPrimitive
// 修改后功能: Metal overlay 新增 rounded-rect 槽与激活填充的绘制路径，再为每条 axis 绘制圆形 thumb；按钮路径保留但当前布局为空。
private struct VirtualControlsRoundedRectUniforms {
    var centerClip: SIMD2<Float>
    var halfSizeClip: SIMD2<Float>
    var halfSizePoints: SIMD2<Float>
    var fillColor: SIMD4<Float>
    var cornerRadiusPoints: Float
    var padding: SIMD3<Float> = .zero
}

func encode(
    virtualControls: VirtualControlsState,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    // ...
    for axisLayout in layout.axisSliderLayouts {
        let axisState = virtualControls.axisState(for: axisLayout.kind)
        encodeRoundedRect(primitive: slotPrimitive(for: axisLayout), /* ... */)
        if let fillPrimitive = axisFillPrimitive(axisLayout: axisLayout, axisState: axisState) {
            encodeRoundedRect(primitive: fillPrimitive, /* ... */)
        }
        encodeCircle(
            primitive: axisThumbPrimitive(axisLayout: axisLayout, axisState: axisState),
            /* ... */
        )
    }
}

private func axisAccentColor(for kind: VirtualAxisKind, alpha: Float) -> SIMD4<Float> {
    switch kind {
    case .steering:
        return rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, alpha)
    case .throttle:
        return rgba(52.0 / 255.0, 199.0 / 255.0, 89.0 / 255.0, alpha)
    case .brake:
        return rgba(1, 149.0 / 255.0, 0, alpha)
    }
}
```

### 3.2 `VirtualControls.metal`

修改前：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/VirtualControls.metal
// 函数/作用域: virtualControlsCircleVertexMain / virtualControlsCircleFragmentMain / virtualControlsGlyphVertexMain / virtualControlsGlyphFragmentMain
// 修改前功能: shader 只支持圆形 primitive 和 A/B glyph，没有 rounded-rect 槽的 GPU 路径。
#include <metal_stdlib>

using namespace metal;

struct VirtualControlsCircleUniforms { /* ... */ };
struct VirtualControlsGlyphUniforms { /* ... */ };

vertex VirtualControlsRasterizerData virtualControlsCircleVertexMain(/* ... */) { /* ... */ }
fragment float4 virtualControlsCircleFragmentMain(/* ... */) { /* ... */ }
vertex VirtualControlsRasterizerData virtualControlsGlyphVertexMain(/* ... */) { /* ... */ }
fragment float4 virtualControlsGlyphFragmentMain(/* ... */) { /* ... */ }
```

修改后：

```metal
// 文件路径: GameEngine_Ver_2/Shaders/VirtualControls.metal
// 函数/作用域: VirtualControlsRoundedRectUniforms / virtualControlsRoundedRectVertexMain / roundedRectDistance / virtualControlsRoundedRectFragmentMain
// 修改后功能: shader 新增 rounded-rect 顶点/片元路径，用于 slider 槽和激活填充的 GPU 抗锯齿绘制。
#include <metal_stdlib>

using namespace metal;

struct VirtualControlsRoundedRectUniforms {
    float2 centerClip;
    float2 halfSizeClip;
    float2 halfSizePoints;
    float4 fillColor;
    float cornerRadiusPoints;
    float3 padding;
};

vertex VirtualControlsRasterizerData virtualControlsRoundedRectVertexMain(
    constant float2 *localPositions [[buffer(0)]],
    constant VirtualControlsRoundedRectUniforms& uniforms [[buffer(1)]],
    uint vertexID [[vertex_id]]
) {
    // ... 把逻辑尺寸的半宽高转换到 clip space ...
}

static float roundedRectDistance(float2 point, float2 halfSize, float cornerRadius) {
    // ... 计算 point 到圆角矩形边界的 signed distance ...
}

fragment float4 virtualControlsRoundedRectFragmentMain(
    VirtualControlsRasterizerData in [[stage_in]],
    constant VirtualControlsRoundedRectUniforms& uniforms [[buffer(0)]]
) {
    // ... 用 distance field + fwidth 做抗锯齿覆盖率 ...
}
```

### 3.3 `UIViewVirtualControlsOverlayView.swift`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: draw(_:) / drawJoystick(layout:)
// 修改前功能: UIView fallback 仍然画摇杆 base / knob，再画圆按钮。
override func draw(_ rect: CGRect) {
    guard let layout = state.layout else {
        return
    }

    drawJoystick(layout: layout)
    drawButtons(layout: layout)
}

private func drawJoystick(layout: VirtualControlsLayout) {
    let baseRect = CGRect(
        x: layout.joystickBaseCenter.x - layout.joystickBaseRadius,
        y: layout.joystickBaseCenter.y - layout.joystickBaseRadius,
        width: layout.joystickBaseRadius * 2,
        height: layout.joystickBaseRadius * 2
    )
    // ... 画 base 和 knob ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: draw(_:) / drawAxisSliders(layout:) / axisAccentColor(for:)
// 修改后功能: UIView fallback 跟随新 contract 绘制 slider 槽、激活填充和圆形 thumb，保持与 Metal 路径同语义的视觉表达。
override func draw(_ rect: CGRect) {
    guard let layout = state.layout else {
        return
    }

    drawAxisSliders(layout: layout)
    drawButtons(layout: layout)
}

private func drawAxisSliders(layout: VirtualControlsLayout) {
    for axisLayout in layout.axisSliderLayouts {
        let axisState = state.axisState(for: axisLayout.kind)
        let slotPath = UIBezierPath(
            roundedRect: axisLayout.slotFrame,
            cornerRadius: min(axisLayout.slotFrame.width, axisLayout.slotFrame.height) * 0.5
        )
        // ... 画槽 ...
        // ... 画 activeFillFrame ...
        // ... 画 thumb ...
    }
}

private func axisAccentColor(for kind: VirtualAxisKind) -> UIColor {
    switch kind {
    case .steering:
        return .systemCyan
    case .throttle:
        return .systemGreen
    case .brake:
        return .systemOrange
    }
}
```

变更说明：

- `VirtualControlsMetalRenderer.swift` 与 `UIViewVirtualControlsRenderer.swift` 本轮没有改，因为它们只是转发 `VirtualControlsState`；真正需要改的是底层绘制实现。
- `iOSViewController.swift` 本轮也没有改，因为 `.metal` 本来就是默认 render mode，阶段 3 只需要把它依赖的输入/渲染 contract 改正确。
- 这轮 `UIView` 路径虽然继续保留 `drawButtons(layout:)`，但因为 `buttonLayouts` 当前为空，所以第一版正式布局只会显示三条 slider。

## 4. 验证结果

构建验证结果以 `xcodebuild` 为准；macOS / iOS 两个平台 Debug 都已通过。剩余 warning 仍然是仓库里原本就存在的 `CarPreviewEngine.swift` / `TriangleDemoEngine.swift` actor isolation warning，以及 `AppIntents` metadata warning，不是本轮阶段 3 新引入的问题。

```bash
# 文件路径: 阶段 3 构建验证（macOS + iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS|iOS" build
# 功能说明: 双平台构建成功；以下 warning 是本轮构建时仍然存在的旧 warning 摘要。
xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" build
warning: GameEngine_Ver_2/Engine/CarPreviewEngine.swift:78:42: main actor-isolated static property 'lowPolyCar1' can not be referenced from a nonisolated context
warning: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:24:76: main actor-isolated static property 'unitTriangle' can not be referenced from a nonisolated context
warning: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:25:47: main actor-isolated static property 'accent' can not be referenced from a nonisolated context
warning: Metadata extraction skipped. No AppIntents.framework dependency found.
** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
warning: GameEngine_Ver_2/Engine/CarPreviewEngine.swift:78:42: main actor-isolated static property 'lowPolyCar1' can not be referenced from a nonisolated context
warning: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:24:76: main actor-isolated static property 'unitTriangle' can not be referenced from a nonisolated context
warning: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift:25:47: main actor-isolated static property 'accent' can not be referenced from a nonisolated context
warning: Metadata extraction skipped. No AppIntents.framework dependency found.
** BUILD SUCCEEDED **
```

补充说明：

- 本轮中途 `VirtualControlsSystem.swift` 曾因遗漏旧的 `distance(from:to:)` helper 而导致一次构建失败，随后已补回 helper 并复验通过；当前工作区保留的是修正后的成功版本。
- `ReadLints` 在 `VirtualControlsMetalPipeline.swift` 上仍然返回了一组明显过期的 SourceKit 报错，但与实际 `xcodebuild` 结果不一致，因此本阶段以双平台编译通过为最终验证结论。
