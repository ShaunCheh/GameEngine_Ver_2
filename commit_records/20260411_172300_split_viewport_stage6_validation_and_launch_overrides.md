# 20260411_172300_split_viewport_stage6_validation_and_launch_overrides

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 6：回归验证与残余问题收口”实施后，本轮工作区里的实际代码改动与验证结果。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮 iOS simulator / macOS 的实际验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只有一个源码文件发生持续性改动：`GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift`。其余主要是回归验证与结果留档。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段6”直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
```

## 1. `iOSAppDelegate.swift` 从固定启动装配升级为“可覆盖的验证启动入口”

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数名: application(_:didFinishLaunchingWithOptions:)
// 功能说明: 修改前 iOS 启动入口始终直接构造默认的 iOSViewController，无法在不改代码的前提下切换分屏比例或虚拟手柄 backend。
#if os(iOS)
import UIKit

@main
final class iOSAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let viewController = iOSViewController()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = viewController
        window.backgroundColor = .systemBackground
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

#endif
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数名: application(_:didFinishLaunchingWithOptions:) / resolvedLaunchConfiguration() / logLaunchConfiguration(_:)
// 功能说明: 阶段6把 iOS 启动入口升级成可由环境变量覆盖的装配点，这样 simulator 可以无改代码切换 gameplay ratio 和 metal/uiView backend。
#if os(iOS)
import CoreGraphics
import UIKit

@main
final class iOSAppDelegate: UIResponder, UIApplicationDelegate {
    private struct LaunchConfiguration {
        var virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal
        var splitViewportConfiguration = SplitVerticalViewportConfiguration()
    }

    private enum LaunchEnvironmentKey {
        static let virtualControlsRenderMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE"
        static let gameplayHeightRatio = "GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO"
    }

    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let launchConfiguration = resolvedLaunchConfiguration()
        let viewController = iOSViewController(
            virtualControlsRenderMode: launchConfiguration.virtualControlsRenderMode,
            splitViewportConfiguration: launchConfiguration.splitViewportConfiguration
        )
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = viewController
        window.backgroundColor = .systemBackground
        window.makeKeyAndVisible()
        self.window = window
        logLaunchConfiguration(launchConfiguration)
        return true
    }

    private func resolvedLaunchConfiguration() -> LaunchConfiguration {
        let environment = ProcessInfo.processInfo.environment
        var launchConfiguration = LaunchConfiguration()

        if let renderModeValue = environment[LaunchEnvironmentKey.virtualControlsRenderMode],
           let renderMode = iOSVirtualControlsRenderMode(launchEnvironmentValue: renderModeValue) {
            launchConfiguration.virtualControlsRenderMode = renderMode
        }

        if let gameplayHeightRatioValue = environment[LaunchEnvironmentKey.gameplayHeightRatio],
           let gameplayHeightRatio = Double(gameplayHeightRatioValue) {
            launchConfiguration.splitViewportConfiguration.gameplayHeightRatio = CGFloat(gameplayHeightRatio)
        }

        return launchConfiguration
    }

    private func logLaunchConfiguration(_ launchConfiguration: LaunchConfiguration) {
        let renderModeLabel = launchConfiguration.virtualControlsRenderMode == .metal ? "metal" : "uiView"
        NSLog(
            "[iOSAppDelegate] splitViewport gameplayHeightRatio=%.2f renderMode=%@",
            launchConfiguration.splitViewportConfiguration.gameplayHeightRatio,
            renderModeLabel
        )
    }
}

private extension iOSVirtualControlsRenderMode {
    init?(launchEnvironmentValue: String) {
        switch launchEnvironmentValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "metal":
            self = .metal
        case "uiview", "ui_view", "ui-view":
            self = .uiView
        default:
            return nil
        }
    }
}

#endif
```

变更说明：

- 这次真正的源码改动只有这一处，但它解决的是阶段6验证的根因问题：之前每切一组比例或 backend 都要改装配代码，验证成本高且容易污染工作区。
- 现在 iOS 启动入口已经支持通过环境变量切换 `gameplayHeightRatio` 与 `virtualControlsRenderMode`，后续继续做验证或回归时不需要反复改源码。
- `iOSViewController` 的职责没有被反向侵入；启动层只负责解析覆盖配置，再把结果传进去。

## 2. `iOSAppDelegate.swift` 新增 backend / ratio 的解耦解析逻辑

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数名: application(_:didFinishLaunchingWithOptions:)
// 功能说明: 修改前没有任何启动参数解析逻辑，因此无法在同一份构建上批量验证 0.5 / 0.65 和 metal / uiView 的组合。
let viewController = iOSViewController()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift
// 函数名: LaunchEnvironmentKey / resolvedLaunchConfiguration() / iOSVirtualControlsRenderMode.init?(launchEnvironmentValue:)
// 功能说明: 阶段6把分屏比例和手柄渲染后端拆成两个独立环境变量，保持“怎么分屏”和“怎么画手柄”继续正交。
private enum LaunchEnvironmentKey {
    static let virtualControlsRenderMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE"
    static let gameplayHeightRatio = "GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO"
}

private func resolvedLaunchConfiguration() -> LaunchConfiguration {
    let environment = ProcessInfo.processInfo.environment
    var launchConfiguration = LaunchConfiguration()

    if let renderModeValue = environment[LaunchEnvironmentKey.virtualControlsRenderMode],
       let renderMode = iOSVirtualControlsRenderMode(launchEnvironmentValue: renderModeValue) {
        launchConfiguration.virtualControlsRenderMode = renderMode
    }

    if let gameplayHeightRatioValue = environment[LaunchEnvironmentKey.gameplayHeightRatio],
       let gameplayHeightRatio = Double(gameplayHeightRatioValue) {
        launchConfiguration.splitViewportConfiguration.gameplayHeightRatio = CGFloat(gameplayHeightRatio)
    }

    return launchConfiguration
}

private extension iOSVirtualControlsRenderMode {
    init?(launchEnvironmentValue: String) {
        switch launchEnvironmentValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "metal":
            self = .metal
        case "uiview", "ui_view", "ui-view":
            self = .uiView
        default:
            return nil
        }
    }
}
```

变更说明：

- `GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO` 只负责比例。
- `GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE` 只负责 `.metal` / `.uiView`。
- 这样阶段6的四组验证都可以建立在同一份 simulator 构建产物上完成。

## 3. 阶段6实际回归命令与验证产物

```bash
# 文件路径: iOS simulator 验证命令
# 函数名: xcrun simctl launch --console "<device-id>" "shaunyu.GameEngine-Ver-2"
# 功能说明: 阶段6实际使用 SIMCTL_CHILD_ 前缀环境变量向 app 进程注入 split 比例与 backend 配置，而不是改源码后二次构建。
SIMCTL_CHILD_GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO=0.5 \
SIMCTL_CHILD_GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE=metal \
xcrun simctl launch --console "044D7F0E-9188-4A5F-8585-FA072F2FF30F" "shaunyu.GameEngine-Ver-2"

SIMCTL_CHILD_GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO=0.65 \
SIMCTL_CHILD_GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE=metal \
xcrun simctl launch --console "044D7F0E-9188-4A5F-8585-FA072F2FF30F" "shaunyu.GameEngine-Ver-2"

SIMCTL_CHILD_GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO=0.5 \
SIMCTL_CHILD_GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE=uiView \
xcrun simctl launch --console "044D7F0E-9188-4A5F-8585-FA072F2FF30F" "shaunyu.GameEngine-Ver-2"

SIMCTL_CHILD_GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO=0.65 \
SIMCTL_CHILD_GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE=uiView \
xcrun simctl launch --console "044D7F0E-9188-4A5F-8585-FA072F2FF30F" "shaunyu.GameEngine-Ver-2"
```

```bash
# 文件路径: build/stage6_validation_artifacts
# 函数名: xcrun simctl io "<device-id>" screenshot "<output>.png"
# 功能说明: 阶段6一共落了 4 张 simulator 截图，分别对应两组比例与两套 backend 组合。
ratio_0_50_backend_metal.png
ratio_0_50_backend_uiview.png
ratio_0_65_backend_metal.png
ratio_0_65_backend_uiview.png
```

```bash
# 文件路径: iOS 启动日志
# 函数名: NSLog("[iOSAppDelegate] splitViewport gameplayHeightRatio=%.2f renderMode=%@")
# 功能说明: 下面是四组验证中实际打印出来的启动配置摘要，说明 ratio 与 backend 都被成功注入并生效。
[iOSAppDelegate] splitViewport gameplayHeightRatio=0.50 renderMode=metal
[iOSAppDelegate] splitViewport gameplayHeightRatio=0.65 renderMode=metal
[iOSAppDelegate] splitViewport gameplayHeightRatio=0.50 renderMode=uiView
[iOSAppDelegate] splitViewport gameplayHeightRatio=0.65 renderMode=uiView
```

```bash
# 文件路径: iOS 运行日志
# 函数名: MetalRenderer.logCachedFrame(frameIndex:presentation:viewportCount:)
# 功能说明: 四组 iOS 运行日志都持续打印 viewportCount=2，说明 splitVertical 路径在 runtime 里已经稳定产出 gameplay / virtualControls 两个 viewport。
[MetalRenderer] kind=cachedFrame frame=1 visible=true viewportCount=2 drawablePixelSize=(1206.0,2622.0)
```

验证观察：

- `ratio_0_50_backend_metal.png`：上半区只显示三角形，下半区显示 Metal 手柄。
- `ratio_0_65_backend_metal.png`：游戏区明显更高，controls 区明显更矮，比例变更有效。
- `ratio_0_50_backend_uiview.png`：UIView fallback 也稳定落在下半区，没有出现 overlay 错位。
- `ratio_0_65_backend_uiview.png`：比例变化后 UIView fallback 仍保持稳定，没有出现额外偏移。

## 4. macOS 验证结果与当前自动化边界

```bash
# 文件路径: macOS 运行验证
# 函数名: open -n "build/stage6_validation_macos/Build/Products/Debug/GameEngine_Ver_2.app" / 窗口查询脚本
# 功能说明: 阶段6确认了 macOS app 可以被系统正常拉起，并且存在前台窗口；这说明阶段1到阶段5的改动没有破坏桌面端基本显示链路。
{
    Height = 448;
    Width = 640;
    X = 333;
    Y = 117;
}
```

```bash
# 文件路径: macOS 自动截图尝试
# 函数名: screencapture -l "<window-id>" / CGWindowListCreateImage
# 功能说明: 阶段6尝试把 macOS 窗口内容自动截图留档，但当前系统上的窗口图像采集链路存在限制，因此没有把这部分失败误判成代码问题。
could not create image from window
CGWindowListCreateImage unavailable in macOS 15.0; please use ScreenCaptureKit instead
```

说明：

- macOS 侧已经完成“构建通过 + 应用可启动 + 窗口存在”的自动化验证。
- 但窗口内容截图没有自动拿到，因此“桌面端三角形画面”的最终确认仍比 iOS 少一层视觉留档。

## 5. 本阶段刻意没有做的事

```bash
# 文件路径: iOS 触摸自动化
# 函数名: simctl / 当前 demo 场景
# 功能说明: 阶段6没有伪造触摸事件去证明“上半区点击不被手柄消费、底部摇杆按钮可实际操作”，因为当前验证链路有两个客观限制。
1. simctl 当前没有直接可用的多点触控注入能力
2. 当前 demo 场景没有“点击后会出现可视反馈”的 gameplay 元素
```

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数名: UIViewVirtualControlsOverlayView
// 功能说明: 阶段6没有追加 controls 容器视图，因为四张 iOS 截图已经证明 UIView fallback 在 splitVertical 下没有明显错位。
final class UIViewVirtualControlsOverlayView: UIView
```

说明：

- 也就是说，阶段6已经把“能自动化且有价值的验证”尽量覆盖了。
- 剩余未自动化的点主要是交互手感与触摸消费语义，需要后续人工 spot-check。

## 结果总结

- 阶段6新增了一个长期可复用的 iOS 启动覆盖入口，后续验证 ratio / backend 不需要再改代码。
- iOS simulator 已实际验证 `0.5` / `0.65` 两组比例，以及 `.metal` / `.uiView` 两种后端，视觉结果符合预期。
- UIView fallback 没有出现 splitVertical 错位，因此当前不需要追加 controls 容器修正阶段。
- macOS 侧已确认构建通过、应用可启动且窗口存在，但窗口内容截图受系统图像采集限制未自动留档。

## 验证结果

```bash
# 文件路径: 代码诊断
# 函数名: ReadLints(paths: ["GameEngine_Ver_2/Platform/iOS/iOSAppDelegate.swift"])
# 功能说明: 阶段6新增的启动配置覆盖逻辑没有引入新的 IDE 诊断问题。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段6修改后，iOS 路径编译通过，说明启动配置覆盖逻辑没有破坏移动端构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段6修改后，macOS 路径也编译通过，说明新增的 iOS 启动覆盖逻辑没有波及桌面端构建。
# 结果: BUILD SUCCEEDED
```
