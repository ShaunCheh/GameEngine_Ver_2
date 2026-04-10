# 20260410_112717_stage3_viewport_system

## 记录范围

- 本文件如实记录“实施阶段 3”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short -- ...`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把“显示事实 -> 可渲染矩形”的中间层正式抽成 `ViewportSystem`，不再把 viewport 类型和默认全屏计算逻辑临时内联在 `RuntimeFramePipeline` 或 `GameRuntime` 中。
- 这次修改没有实现分屏、letterbox、fixed aspect，也没有迁移虚拟控件到 viewport 语义。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Runtime/GameRuntime.swift`
  - `GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift`
- 新增文件：
  - `GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift`
  - `GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift" "GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift" "GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift"
# 功能说明: 下面是生成本记录前，与阶段 3 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
 M GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift
?? GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
?? GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
```

## 1. 新增独立的 viewport 类型定义文件

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 3 之前没有独立的 viewport 类型定义文件，ViewportID / ViewportDescriptor / ViewportLayout 仍然挤在 RuntimeFramePipeline.swift 里。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift | 函数: 不适用（ViewportPolicy, ViewportID, ViewportLayout）
// 修改后功能: 把 viewport 相关的核心类型提升到独立显示模块，统一承载 policy、viewport 标识和可渲染矩形数据结构。
import CoreGraphics
import Foundation

enum ViewportPolicy: Equatable {
    case singleFullSurface
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
}

struct ViewportDescriptor: Equatable {
    var id: ViewportID
    var rectPxTopLeft: CGRect
}

struct ViewportLayout: Equatable {
    // All viewport rectangles use top-left pixel coordinates so UI, input,
    // and renderer code can share the same geometry convention.
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]
}
```

变更说明：

- `ViewportPolicy` 正式落地，第一版只支持 `.singleFullSurface`，与 plan 保持一致。
- `ViewportLayout` 从“运行时临时结构”变成“显示系统结构”，为后续 `ViewportSystem.compute(...)`、renderer 和 UI 共享。
- 注释明确了当前 viewport 使用左上角像素坐标，这个约定会影响后续 renderer、输入与 UI 的几何语义。

## 2. 新增独立的 `ViewportSystem.compute(...)`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift | 函数: 不适用（文件不存在）
// 修改前功能: 阶段 3 之前没有独立的 ViewportSystem，默认全屏 viewport 的计算逻辑散落在 RuntimeFramePipeline.swift 和 GameRuntime.swift 的临时实现里。
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift | 函数: compute(presentation:policy:), normalizedDrawableSize(from:)
// 修改后功能: ViewportSystem 负责把 presentation 真值翻译成 viewport 布局，第一版只实现单全屏策略。
import CoreGraphics
import Foundation

enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            let drawableSize = normalizedDrawableSize(from: presentation)
            return ViewportLayout(
                presentationPixelSize: drawableSize,
                viewports: [
                    ViewportDescriptor(
                        id: .main,
                        rectPxTopLeft: CGRect(origin: .zero, size: drawableSize)
                    )
                ]
            )
        }
    }

    private static func normalizedDrawableSize(from presentation: PresentationState) -> CGSize {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return CGSize(
            width: max(drawableSize.width, 0),
            height: max(drawableSize.height, 0)
        )
    }
}
```

变更说明：

- 默认全屏 viewport 的生成逻辑已经从临时 helper 升级为正式 `ViewportSystem.compute(...)`。
- `normalizedDrawableSize(from:)` 对 drawable 尺寸做了最小归一化，避免后续直接把负值或异常值传给 viewport。
- 第一版仍然只用 `presentation.resolvedDrawablePixelSize` 生成一个 `main` viewport，没有提前引入额外策略。

## 3. `RuntimeFramePipeline` 移除内联 viewport 临时实现

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（ViewportID, ViewportDescriptor, ViewportLayout, singleFullSurface(for:)）
// 修改前功能: viewport 相关类型和默认单全屏计算逻辑都内联在 RuntimeFramePipeline.swift 中，显示模型和帧管线边界仍然混在一起。
import CoreGraphics
import Foundation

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

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
}

struct ViewportDescriptor: Equatable {
    var id: ViewportID
    var rectPxTopLeft: CGRect
}

struct ViewportLayout: Equatable {
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]

    static func singleFullSurface(for presentation: PresentationState) -> ViewportLayout {
        let drawableSize = presentation.resolvedDrawablePixelSize
        return ViewportLayout(
            presentationPixelSize: drawableSize,
            viewports: [
                ViewportDescriptor(
                    id: .main,
                    rectPxTopLeft: CGRect(origin: .zero, size: drawableSize)
                )
            ]
        )
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/RuntimeFramePipeline.swift | 函数: 不适用（RuntimeFrameContext）
// 修改后功能: RuntimeFramePipeline 只保留帧上下文本身，不再承担 viewport 类型定义和布局计算逻辑。
import Foundation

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

变更说明：

- `RuntimeFrameContext` 继续保留 `viewportLayout` 字段，说明 runtime 仍然是 viewport 的消费方。
- 被移走的是 viewport 类型定义和默认全屏布局逻辑，不是 `viewportLayout` 这个上下文槽位本身。
- `RuntimeFramePipeline` 的职责因此更单一：只定义帧上下文和渲染/输入消费者协议。

## 4. `GameRuntime` 改为通过 `ViewportSystem.compute(...)` 生成布局

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: init(...), convenience init(...), currentViewportLayout(from:)
// 修改前功能: GameRuntime 虽然已经在每帧生成 viewportLayout，但没有独立的 viewport policy 成员，默认全屏布局仍直接依赖 ViewportLayout.singleFullSurface(for:)。
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem

    init(
        engine: any EngineCore,
        frameDriver: any FrameDriver,
        inputQueue: InputQueue,
        inputSystem: InputSystem
    ) {
        self.engine = engine
        self.frameDriver = frameDriver
        self.inputQueue = inputQueue
        self.inputSystem = inputSystem
    }

    private func currentViewportLayout(from presentation: PresentationState?) -> ViewportLayout? {
        guard let presentation else {
            return nil
        }

        return .singleFullSurface(for: presentation)
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/GameRuntime.swift | 函数: init(...), convenience init(...), currentViewportLayout(from:)
// 修改后功能: GameRuntime 正式持有 viewport policy，并通过 ViewportSystem.compute(...) 统一生成 viewportLayout。
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem
    private let viewportPolicy: ViewportPolicy

    init(
        engine: any EngineCore,
        frameDriver: any FrameDriver,
        inputQueue: InputQueue,
        inputSystem: InputSystem,
        viewportPolicy: ViewportPolicy = .singleFullSurface
    ) {
        self.engine = engine
        self.frameDriver = frameDriver
        self.inputQueue = inputQueue
        self.inputSystem = inputSystem
        self.viewportPolicy = viewportPolicy
    }

    convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
        self.init(
            engine: engine,
            frameDriver: frameDriver,
            inputQueue: InputQueue(),
            inputSystem: InputSystem(),
            viewportPolicy: .singleFullSurface
        )
    }

    private func currentViewportLayout(from presentation: PresentationState?) -> ViewportLayout? {
        guard let presentation else {
            return nil
        }

        return ViewportSystem.compute(
            presentation: presentation,
            policy: viewportPolicy
        )
    }
}
```

变更说明：

- `GameRuntime` 现在有了明确的 `viewportPolicy` 成员，不再把策略写死在局部 helper 调用里。
- 现有 convenience initializer 仍然默认传 `.singleFullSurface`，所以这一步不会改变当前运行行为。
- `currentViewportLayout(from:)` 现在走的是正式 `ViewportSystem.compute(...)`，后续再加 fixed aspect、split-screen 时不用再改 runtime 的调用边界。

## 5. 与阶段 3 相关但本轮实际没有改动的部分

- `RenderSurface.swift` 和 `PresentationState` 本轮没有变化，阶段 2 已经把显示事实补真。
- `VirtualControlsSystem` 仍然直接读取 `context.renderSurface`，本轮没有迁移到 `viewportLayout`。
- `MetalRenderer` 仍然只是空骨架，本轮只是在为后续 renderer 铺正 viewport 边界。

## 6. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(ViewportPolicy.swift, ViewportSystem.swift, RuntimeFramePipeline.swift, GameRuntime.swift)
# 功能说明: 检查阶段 3 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS app target 在引入独立 ViewportSystem 后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在引入独立 ViewportSystem 后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 3 的核心目标：把 viewport 从 runtime 临时实现升级成正式显示系统模块。
- 当前 `GameRuntime` 已经通过 `ViewportSystem.compute(...)` 统一生成 `viewportLayout`，后续 renderer、UI 和输入都可以围绕这层继续演进。
- 这一步仍然只实现了单全屏策略，没有越界到后续阶段的复杂 viewport 策略或真实 Metal 渲染实现。
