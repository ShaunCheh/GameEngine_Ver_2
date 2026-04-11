# 20260411_165727_split_viewport_stage5_ios_assembly_and_platform_defaults

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 5：把比例可调配置接入 iOS 装配层，并保持 backend 切换正交”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成了平台装配层的 viewport policy 注入与平台默认值收口；没有进入阶段 6 的 simulator 截图与双 backend 手动回归。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段5”直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
```

## 1. `iOSViewController.swift` 接入可配置的 split viewport 装配入口

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: 属性定义 / init(virtualControlsRenderMode:)
// 功能说明: 修改前 iOS 层只有 virtualControlsRenderMode，runtime 仍使用默认 singleFullSurface，无法从装配层直接注入 splitVertical 比例配置。
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)

    init(virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal) {
        self.virtualControlsRenderMode = virtualControlsRenderMode
        super.init(nibName: nil, bundle: nil)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: 属性定义 / init(virtualControlsRenderMode:splitViewportConfiguration:)
// 功能说明: 阶段5把 splitViewportConfiguration 提升到 iOS 装配层显式参数，并让 runtime 默认走 .splitVertical(...)，从而支持 0.5、0.6 等不同比例的上下分屏。
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .splitVertical(splitViewportConfiguration)
    )

    init(
        virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal,
        splitViewportConfiguration: SplitVerticalViewportConfiguration = SplitVerticalViewportConfiguration()
    ) {
        self.virtualControlsRenderMode = virtualControlsRenderMode
        self.splitViewportConfiguration = splitViewportConfiguration
        super.init(nibName: nil, bundle: nil)
    }
}
```

变更说明：

- 这一步把“游戏和手柄怎么分屏”的配置入口正式放回 iOS 装配层，而不是继续隐含在 runtime 默认值里。
- `SplitVerticalViewportConfiguration()` 作为默认值，意味着 iOS 默认已经进入上下分屏路径，且默认比例就是当前配置结构里的 `0.5`。
- 同时保留了初始化时自定义配置的能力，后续可以直接从 `AppDelegate` 或其他装配入口传入 `0.6`、`0.65` 等比例。

## 2. `iOSViewController.swift` 保持 backend 切换与分屏策略正交

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: loadView()
// 功能说明: 修改前 virtualControlsRenderMode 既是 iOS 唯一可见装配参数，也容易让“怎么画手柄”和“怎么分屏”在装配层混成一类问题。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        metalRenderer.setVirtualControlsOverlayEnabled(virtualControlsRenderMode == .metal)
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
    if let virtualControlsRenderer {
        runtime.addFrameRenderer(virtualControlsRenderer)
    }
    installVirtualControlsOverlayIfNeeded()
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: loadView()
// 功能说明: 阶段5没有改动手柄 backend 切换逻辑；virtualControlsRenderMode 仍然只决定 Metal / UIView 怎么画手柄，不决定 viewport policy。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        metalRenderer.setVirtualControlsOverlayEnabled(virtualControlsRenderMode == .metal)
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
    if let virtualControlsRenderer {
        runtime.addFrameRenderer(virtualControlsRenderer)
    }
    installVirtualControlsOverlayIfNeeded()
}
```

变更说明：

- 这里故意“没改”也很关键，因为它说明分屏策略并没有和 `.metal` / `.uiView` 手柄后端耦合。
- 阶段5之后，`virtualControlsRenderMode` 仍只回答“手柄怎么画”，而 `splitViewportConfiguration` 只回答“游戏和手柄怎么分屏”。
- 这样后续阶段 6 做 `.metal` / `.uiView` 双 backend 回归时，装配职责边界是清晰的。

## 3. `macOSViewController.swift` 显式固定桌面端为 `singleFullSurface`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数名: 属性定义
// 功能说明: 修改前 macOS 仍依赖 GameRuntime 的默认 viewportPolicy，虽然行为上还是全屏单 viewport，但平台意图没有在装配层显式表达。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = macOSGameView(runtime: runtime)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数名: 属性定义
// 功能说明: 阶段5把 macOS 的 singleFullSurface 也显式写在装配层里，避免 iOS 默认改成 splitVertical 后把桌面端语义“顺带继承”走样。
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .singleFullSurface
    )
    private lazy var gameView = macOSGameView(runtime: runtime)
}
```

变更说明：

- 这是一个“显式化平台默认值”的修改，不是行为倒置。
- 它的目的，是把 iOS 与 macOS 的 viewport policy 装配决策分开写清楚，避免移动端分屏策略意外扩散到桌面端。

## 4. 本阶段刻意没有做的事

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSVirtualControlsRenderMode.swift
// 函数名: iOSVirtualControlsRenderMode
// 功能说明: 阶段5没有修改这个枚举的职责，它仍然只描述手柄渲染后端，而不是 viewport policy。
enum iOSVirtualControlsRenderMode {
    case metal
    case uiView
}
```

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数名: application(_:didFinishLaunchingWithOptions:)
// 功能说明: 阶段5先把 splitViewportConfiguration 接到 iOSViewController 的初始化接口上，但还没有在 AppDelegate 中演示第二组比例参数。
let viewController = iOSViewController()
```

说明：

- 也就是说，阶段5解决的是“装配层能不能明确配置分屏策略与比例”。
- 但“两组比例 + 双 backend 的 simulator 回归验证”仍属于阶段6，不在这次记录范围内。

## 结果总结

- `iOSViewController` 现在已经显式支持 `splitViewportConfiguration` 参数，并默认把 runtime 装配成 `.splitVertical(...)`。
- `virtualControlsRenderMode` 的职责没有被污染，仍只负责手柄绘制 backend 选择。
- `macOSViewController` 现在也显式固定为 `.singleFullSurface`，平台意图更清楚。
- 阶段5之后，iOS 层已经具备直接构造不同比例上下分屏运行时的能力。

## 验证结果

```bash
# 文件路径: 代码诊断
# 函数名: ReadLints(paths: ["GameEngine_Ver_2/Platform/iOS/iOSViewController.swift", "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift"])
# 功能说明: 阶段5修改后，两个直接变更文件未引入新的 IDE 诊断问题。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段5修改后，iOS 路径编译通过，说明 splitVertical 的默认装配接入没有破坏移动端构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段5修改后，macOS 路径也编译通过，说明显式 singleFullSurface 装配没有引入桌面端回归。
# 结果: BUILD SUCCEEDED
```
