# 20260411_163532_split_viewport_stage1_models_and_entrypoints

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 1：扩展视口模型与配置入口”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成了 `ViewportPolicy` / `ViewportID` 的分屏建模，以及 `GameRuntime` 的 `viewportPolicy` 注入入口；没有进入阶段 2 的真实上下分屏几何计算。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift" "GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift" "GameEngine_Ver_2/Runtime/GameRuntime.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段1”直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
 M GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
 M GameEngine_Ver_2/Runtime/GameRuntime.swift
```

## 1. `ViewportPolicy.swift` 新增上下分屏策略模型和语义化 viewport ID

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
// 函数名: ViewportPolicy / ViewportID
// 功能说明: 修改前只有全屏单视口策略，viewport 语义也只有 `.main`。
import CoreGraphics
import Foundation

enum ViewportPolicy: Equatable {
    case singleFullSurface
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
// 函数名: SplitVerticalViewportConfiguration / ViewportPolicy / ViewportID
// 功能说明: 阶段1先把“上下分屏且比例可调”的数据模型与 viewport 语义 ID 固定下来，为后续真实分屏计算做准备。
import CoreGraphics
import Foundation

struct SplitVerticalViewportConfiguration: Equatable {
    var gameplayHeightRatio: CGFloat = 0.5
    var minimumControlsHeight: CGFloat = 220
}

enum ViewportPolicy: Equatable {
    case singleFullSurface
    case splitVertical(SplitVerticalViewportConfiguration)
}

struct ViewportID: RawRepresentable, Equatable, Hashable {
    var rawValue: String

    static let main = ViewportID(rawValue: "main")
    static let gameplay = ViewportID(rawValue: "gameplay")
    static let virtualControls = ViewportID(rawValue: "virtualControls")
}
```

变更说明：

- `SplitVerticalViewportConfiguration` 是这次阶段1新增的核心数据结构，先承载“上半区游戏、下半区手柄、比例可调”的策略参数。
- `ViewportPolicy` 现在具备 `.splitVertical(...)` 分支，但阶段1还没有让它产生真实的上下两个 viewport。
- `ViewportID` 增加 `gameplay` 和 `virtualControls`，先把后续阶段要用的语义锚点固定下来。

## 2. `ViewportSystem.swift` 为新策略补占位分支，但当前行为保持不变

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: compute(presentation:policy:)
// 功能说明: 修改前只支持 singleFullSurface，直接返回覆盖整块 drawable 的单个 `.main` viewport。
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
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: compute(presentation:policy:) / singleFullSurfaceLayout(from:)
// 功能说明: 阶段1先把 splitVertical 变成合法策略输入，但仍回落到现有全屏布局，保证“只建模、不改行为”也能正常编译运行。
enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            return singleFullSurfaceLayout(from: presentation)
        case .splitVertical:
            // Stage 1 only formalizes the split-viewport data model. Keep the
            // runtime behavior identical to full-surface rendering until
            // stage 2 implements the real gameplay / controls split geometry.
            return singleFullSurfaceLayout(from: presentation)
        }
    }

    private static func singleFullSurfaceLayout(from presentation: PresentationState) -> ViewportLayout {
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
```

变更说明：

- 因为 `ViewportPolicy` 新增了 `.splitVertical(...)`，如果不同时补 `switch` 分支，代码会立刻编译失败。
- 这里显式让 `.splitVertical` 在阶段1回落到 `singleFullSurfaceLayout`，是为了严格维持当前行为不变。
- `singleFullSurfaceLayout(from:)` 的抽取也为阶段2真正实现上下两个 viewport 做了准备。

## 3. `GameRuntime.swift` 增加 `viewportPolicy` 配置入口，避免平台层直接碰内部依赖

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数名: convenience init(engine:frameDriver:) / convenience init(engine:)
// 功能说明: 修改前平台层若想自定义 viewportPolicy，只能走主初始化器并显式传 InputQueue / InputSystem。
convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
    self.init(
        engine: engine,
        frameDriver: frameDriver,
        inputQueue: InputQueue(),
        inputSystem: InputSystem(),
        viewportPolicy: .singleFullSurface
    )
}

convenience init(engine: any EngineCore) {
    self.init(
        engine: engine,
        frameDriver: ManualFrameDriver(),
        inputQueue: InputQueue(),
        inputSystem: InputSystem(),
        viewportPolicy: .singleFullSurface
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/GameRuntime.swift
// 函数名: convenience init(engine:frameDriver:viewportPolicy:) / convenience init(engine:viewportPolicy:)
// 功能说明: 阶段1补齐不暴露 InputQueue / InputSystem 的 viewportPolicy 配置入口，为 iOS/macOS 平台层注入 splitVertical 策略做准备。
convenience init(
    engine: any EngineCore,
    frameDriver: any FrameDriver,
    viewportPolicy: ViewportPolicy
) {
    self.init(
        engine: engine,
        frameDriver: frameDriver,
        inputQueue: InputQueue(),
        inputSystem: InputSystem(),
        viewportPolicy: viewportPolicy
    )
}

convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
    self.init(engine: engine, frameDriver: frameDriver, viewportPolicy: .singleFullSurface)
}

convenience init(engine: any EngineCore, viewportPolicy: ViewportPolicy) {
    self.init(
        engine: engine,
        frameDriver: ManualFrameDriver(),
        viewportPolicy: viewportPolicy
    )
}

convenience init(engine: any EngineCore) {
    self.init(engine: engine, viewportPolicy: .singleFullSurface)
}
```

变更说明：

- 这一步没有改变 `GameRuntime` 的主初始化器，也没有改变默认 policy。
- 它的意义是把 `viewportPolicy` 正式提升为平台层可配置入口，而不要求平台层知道 runtime 内部如何构造 `InputQueue` / `InputSystem`。
- 后续 [GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](GameEngine_Ver_2/Platform/iOS/iOSViewController.swift) 或 [GameEngine_Ver_2/Platform/macOS/macOSViewController.swift](GameEngine_Ver_2/Platform/macOS/macOSViewController.swift) 就能直接注入 `.splitVertical(...)`。

## 4. 本阶段刻意没有做的事

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: compute(presentation:policy:)
// 功能说明: 阶段1还没有真正产出 gameplay / virtualControls 两个 viewport。
// 功能说明: 当前 `.splitVertical` 只是合法输入，还没有触发任何场景区域或输入区域变化。
case .splitVertical:
    return singleFullSurfaceLayout(from: presentation)
```

说明：

- 这条记录是阶段1的关键边界：只建模和开放入口，不提前改变 runtime 行为。
- 也就是说，虽然策略和 ID 已经存在，但当前真实运行效果仍然是全屏单 viewport。

## 结果总结

- `ViewportPolicy` 现在已经具备承载上下分屏策略的正式数据模型。
- `ViewportID` 现在已经具备 `gameplay` 和 `virtualControls` 两个语义 ID。
- `ViewportSystem` 已经能接受 `.splitVertical(...)` 而不破坏编译，但当前仍回落到原有全屏布局。
- `GameRuntime` 已经提供了不暴露内部依赖的 `viewportPolicy` 配置入口。
- 阶段1之后，代码结构已经准备好进入阶段2的真实上下分屏几何实现。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段1修改后，iOS 路径编译通过，说明 splitVertical 数据模型与 runtime 配置入口没有破坏现有构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段1修改后，macOS 路径也编译通过，说明新增 viewportPolicy 配置入口没有引入平台回归。
# 结果: BUILD SUCCEEDED
```

补充验证：

- `ReadLints` 针对 `ViewportPolicy.swift`、`ViewportSystem.swift`、`GameRuntime.swift` 返回 `No linter errors found.`。
