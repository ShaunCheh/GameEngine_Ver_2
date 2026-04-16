# 20260416_212917_stage4_scheme3_ios_assembly_switch

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 4：切换 iOS / macOS 装配到方案三”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、当前源码，以及本轮构建与诊断验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段实际代码改动集中在 [GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](GameEngine_Ver_2/Platform/iOS/iOSViewController.swift)；`macOS` 装配在阶段 2 时已切到方案三 scene-only 链路，本轮只做了边界复核，没有新增代码差异。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 4 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
```

## 1. `iOSViewController.swift` 的场景 renderer 不再只服务 `.uiView` 分支

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配
// 修改前功能: SceneMetalRenderer 只在 `.uiView` 分支下创建，`.metal` 分支仍保留旧 MetalRenderer 兼容路径。
private lazy var sceneMetalRenderer: SceneMetalRenderer? = {
    guard virtualControlsRenderMode == .uiView,
          let device = gameView.metalDevice else {
        return nil
    }

    return SceneMetalRenderer(device: device)
}()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配
// 修改后功能: SceneMetalRenderer 现在作为 iOS 两个渲染模式共享的基础 renderer，统一为 `.metal` / `.uiView` 提供场景链。
private lazy var sceneMetalRenderer = gameView.metalDevice.flatMap { device in
    SceneMetalRenderer(device: device)
}
```

变更说明：

- 这一步把阶段 2 里“只有 `.uiView` 先切到新场景链”的临时状态收束成阶段 4 的正式装配模型。
- 从这里开始，无论手柄最终是 `.metal` 还是 `.uiView`，iOS 的场景 renderer 都统一由 `SceneMetalRenderer` 提供。

## 2. `iOSViewController.swift` 新增 `.metal` 分支专用的 `VirtualControlsMetalRenderer`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配
// 修改前功能: `.metal` 分支没有平台层自己的 VirtualControlsMetalRenderer，仍通过 legacyMetalRenderer 间接走旧路径。
private lazy var combinedMetalFrameDrawer: CombinedMetalFrameDrawer? = {
    guard let sceneMetalRenderer else {
        return nil
    }

    return CombinedMetalFrameDrawer(
        deviceProvider: gameView,
        drawScheduler: gameView,
        sceneRenderer: sceneMetalRenderer
    )
}()

private lazy var legacyMetalRenderer = MetalRenderer(
    deviceProvider: gameView,
    drawScheduler: gameView
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性装配
// 修改后功能: `.metal` 分支在平台层显式创建 VirtualControlsMetalRenderer，并把它作为 CombinedMetalFrameDrawer 的 overlay renderer。
private lazy var virtualControlsMetalRenderer: VirtualControlsMetalRenderer? = {
    guard virtualControlsRenderMode == .metal,
          let device = gameView.metalDevice else {
        return nil
    }

    return VirtualControlsMetalRenderer(device: device)
}()

private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    return renderers
}()

private lazy var combinedMetalFrameDrawer: CombinedMetalFrameDrawer? = {
    guard let sceneMetalRenderer else {
        return nil
    }

    return CombinedMetalFrameDrawer(
        deviceProvider: gameView,
        drawScheduler: gameView,
        sceneRenderer: sceneMetalRenderer,
        overlayRenderers: combinedMetalOverlayRenderers
    )
}()
```

变更说明：

- 这一步把阶段 3 里已经拆好的 `VirtualControlsMetalRenderer` 正式接进 iOS 平台装配层。
- `CombinedMetalFrameDrawer` 现在拿到的 `overlayRenderers` 数组，在 `.metal` 模式下会包含一个 `VirtualControlsMetalRenderer`；在 `.uiView` 模式下则为空数组。
- `legacyMetalRenderer` 已从 iOS 装配层删除，说明平台入口不再直接依赖旧 `MetalRenderer`。

## 3. `iOSViewController.swift` 的 `loadView()` 正式切到“多个 renderer + 一个 combined drawer”模型

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: loadView()
// 修改前功能: `.uiView` 分支走新 scene-only 链路，`.metal` 分支仍直接装配 legacyMetalRenderer。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    switch virtualControlsRenderMode {
    case .uiView:
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            if let virtualControlsRenderer {
                runtime.addFrameRenderer(virtualControlsRenderer)
            }
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        }
    case .metal:
        if let legacyMetalRenderer {
            legacyMetalRenderer.setVirtualControlsOverlayEnabled(true)
            gameView.metalFrameDrawer = legacyMetalRenderer
            runtime.addFrameRenderer(legacyMetalRenderer)
        }
    }
    installVirtualControlsOverlayIfNeeded()
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: loadView()
// 修改后功能: iOS 两个分支都统一切到 `SceneMetalRenderer + CombinedMetalFrameDrawer` 装配模型；区别只在中间插入的是 Metal 手柄 renderer 还是 UIView fallback renderer。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let sceneMetalRenderer, let combinedMetalFrameDrawer {
        runtime.addFrameRenderer(sceneMetalRenderer)
        switch virtualControlsRenderMode {
        case .metal:
            if let virtualControlsMetalRenderer {
                runtime.addFrameRenderer(virtualControlsMetalRenderer)
            }
        case .uiView:
            if let virtualControlsRenderer {
                runtime.addFrameRenderer(virtualControlsRenderer)
            }
        }
        gameView.metalFrameDrawer = combinedMetalFrameDrawer
        runtime.addFrameRenderer(combinedMetalFrameDrawer)
    }
    installVirtualControlsOverlayIfNeeded()
}
```

变更说明：

- 当前 iOS 的装配顺序已经完全符合计划要求：
  - `.metal`：`SceneMetalRenderer` -> `VirtualControlsMetalRenderer` -> `CombinedMetalFrameDrawer`
  - `.uiView`：`SceneMetalRenderer` -> `UIViewVirtualControlsRenderer` -> `CombinedMetalFrameDrawer`
- `CombinedMetalFrameDrawer` 始终最后注册，满足“先缓存子 renderer，再由 combined 请求 draw”的约束。
- `gameView.metalFrameDrawer` 现在统一指向 `CombinedMetalFrameDrawer`，不再按模式切回旧 `MetalRenderer`。

## 4. 本轮没有新增代码差异但被阶段 4 明确确认的内容

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: loadView()
// 说明: macOS 在阶段 2 时已经切到 `SceneMetalRenderer + CombinedMetalFrameDrawer`。
// 说明: 阶段 4 复核后确认这条装配链已经满足方案三目标，因此本轮没有额外代码修改。

// 文件路径: GameEngine_Ver_2/Platform/
// 函数/命令: rg "\\bMetalRenderer\\b"
// 说明: 本轮额外检查了平台目录下对旧 MetalRenderer 的直接装配引用。
// 结果: No matches found
```

说明：

- 这条记录很重要，因为它解释了为什么阶段 4 的实际 `git diff` 只出现在 iOS 入口文件里。
- `macOS` 并不是漏改，而是在阶段 2 已经提前满足阶段 4 的装配目标，所以本轮只做了确认，没有新增代码差异。

## 结果总结

- iOS 平台装配已正式切到方案三，不再直接装配旧 `MetalRenderer`。
- `.metal` 模式下，`VirtualControlsMetalRenderer` 已经通过 `overlayRenderers` 接入 `CombinedMetalFrameDrawer`。
- `.uiView` 模式下，`UIViewVirtualControlsRenderer` 继续保留为 fallback backend，但场景和 presenter 也已经统一走方案三链路。
- `CombinedMetalFrameDrawer` 在 iOS 入口中已经成为唯一的 `metalFrameDrawer`。

## 验证结果

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮 iOS 平台装配切换后是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```

```bash
# 文件路径: 平台装配引用检查
# 函数/命令: rg "\\bMetalRenderer\\b" GameEngine_Ver_2/Platform
# 功能说明: 确认平台层是否还存在对旧 MetalRenderer 的直接装配引用。
# 结果: No matches found
```

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 验证阶段 4 切换完成后，iOS 平台两种模式共享的新方案三装配链仍可通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 复核 macOS 既有方案三 scene-only 装配链在本轮平台切换后仍可通过编译。
# 结果: 命令 exit code 0（构建通过）
```
