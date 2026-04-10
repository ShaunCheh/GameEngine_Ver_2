# 20260410_155927_stage2_ios_frame_driver_host_alignment

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal呈现链修复_46649272.plan.md` 的“阶段 2：重接装配与平台帧源”实施后，本轮工作区中的代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及上一阶段已经落地的装配状态，但没有直接粘贴原始 `git diff`。
- 由于本轮阶段 2 实际只改到了 iOS 侧帧驱动和 iOS 侧装配文件，所以本文件只记录这两个文件的变化。
- 本文件中的“修改前”指的是“阶段 1 完成后的状态”，因为阶段 0/1 的改动尚未提交；这样才能如实反映刚刚阶段 2 新增的变化。

## 当前改动概览

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"
# 功能说明: 下面是生成本记录前，与阶段 2 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift
```

## 1. `iOSDisplayLinkFrameDriver` 补齐宿主视图绑定语义

### 1.1 新增 `attach(to:)`，把 iOS 帧驱动对齐到宿主视图

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: 类定义与 installFrameHandler(_:)
// 修改前功能: iOS 帧驱动只保存 frameHandler 和 displayLink，自身没有“先绑定宿主视图，再启动帧源”的显式语义。
@MainActor
final class iOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void) {
        frameHandler = handler
    }
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: attach(to:), installFrameHandler(_:)
// 修改后功能: iOS 帧驱动现在显式保存宿主 UIView，并允许在 displayLink 已存在时按宿主重新刷新配置。
@MainActor
final class iOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private weak var hostView: UIView?
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    /// Stores the host view whose screen should drive display-link pacing.
    /// This keeps iOS setup aligned with the macOS path, where the frame driver
    /// is explicitly attached to the rendering host before `start()`.
    func attach(to view: UIView) {
        hostView = view

        if let displayLink {
            configure(displayLink, for: view)
        }
    }

    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void) {
        frameHandler = handler
    }
}
```

变更说明：

- 这一步把 iOS 端补成了和 macOS `attach(to:)` 同类的宿主绑定语义。
- 帧驱动不再默认认为自己总能直接用 `UIScreen.main` 启动；它先持有“当前真正承载渲染的宿主视图”，再基于该宿主决定帧源配置。
- `attach(to:)` 在已有 `displayLink` 时也会重配，这为视图真正进入窗口后刷新宿主屏幕信息留出了入口。

### 1.2 `start()` / `resume()` 改为依赖宿主，并按宿主屏幕配置 display link

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: start(), resume()
// 修改前功能: start() 直接创建并启动 CADisplayLink；resume() 也只是清空 lastTimestamp 后恢复，不感知宿主视图或宿主屏幕。
func start() {
    if let displayLink {
        lastTimestamp = nil
        displayLink.isPaused = false
        return
    }

    let displayLink = CADisplayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
    displayLink.add(to: .main, forMode: .common)

    self.displayLink = displayLink
    lastTimestamp = nil
}

func resume() {
    lastTimestamp = nil
    displayLink?.isPaused = false
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift | 函数: start(), resume(), configure(_:), configure(_:for:)
// 修改后功能: start() 前要求先 attach 宿主视图；start()/resume() 都会按宿主视图所在屏幕重新配置 display link 的 pacing。
func start() {
    if let displayLink {
        lastTimestamp = nil
        configure(displayLink)
        displayLink.isPaused = false
        return
    }

    guard let hostView else {
        assertionFailure("iOSDisplayLinkFrameDriver requires a host view before start()")
        return
    }

    let displayLink = CADisplayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
    configure(displayLink, for: hostView)
    displayLink.add(to: .main, forMode: .common)

    self.displayLink = displayLink
    lastTimestamp = nil
}

func resume() {
    lastTimestamp = nil
    if let displayLink {
        configure(displayLink)
        displayLink.isPaused = false
    }
}

private func configure(_ displayLink: CADisplayLink) {
    guard let hostView else { return }
    configure(displayLink, for: hostView)
}

private func configure(_ displayLink: CADisplayLink, for hostView: UIView) {
    let screen = hostView.window?.screen ?? UIScreen.main
    displayLink.preferredFramesPerSecond = max(screen.maximumFramesPerSecond, 1)
}
```

变更说明：

- `start()` 现在要求先绑定宿主，否则直接断言失败，而不是继续以“不知道宿主是谁”的状态启动帧源。
- `configure(_:for:)` 把帧率节拍明确绑定到宿主视图所在屏幕；若宿主还没挂进窗口，则临时退回 `UIScreen.main`。
- `resume()` 也会重新配置 display link，避免恢复运行时继续沿用过时的宿主屏幕参数。

## 2. `iOSViewController` 把帧驱动 attach 链接入真实装配流程

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView(), viewDidAppear(_:)
// 修改前功能: iOS 端虽然已经完成 runtime / renderer / gameView 的双向装配，但 frameDriver 还没有显式绑定到 gameView。
override func loadView() {
    view = gameView
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
    runtime.addFrameRenderer(virtualControlsRenderer)
    installVirtualControlsOverlay()
}

override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    gameView.handleFocusGained()
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 函数: loadView(), viewDidAppear(_:)
// 修改后功能: iOS 端在装配时先把 frameDriver 绑定到 gameView，并在 viewDidAppear 后按真实窗口/屏幕再次刷新宿主绑定。
override func loadView() {
    view = gameView
    frameDriver.attach(to: gameView)
    runtime.attachRenderSurfaceProvider(gameView)
    runtime.addFrameInputConsumer(virtualControlsSystem)
    if let metalRenderer {
        gameView.metalFrameDrawer = metalRenderer
        runtime.addFrameRenderer(metalRenderer)
    }
    runtime.addFrameRenderer(virtualControlsRenderer)
    installVirtualControlsOverlay()
}

override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    frameDriver.attach(to: gameView)
    gameView.handleFocusGained()
}
```

变更说明：

- `loadView()` 中的第一次 `attach` 解决了“`runtime.start()` 发生前，frameDriver 还没有宿主”的问题。
- `viewDidAppear(_:)` 中的第二次 `attach` 则是为了让宿主视图已经进入窗口后，再按真实 `window.screen` 重新刷新 display link 配置。
- 这一步没有去改 `GameRuntime` 的执行顺序，也没有打断阶段 1 已经形成的 `GameRuntime -> MetalRenderer.renderFrame(_:) -> GameView.requestDraw() -> GameView.draw(in:) -> MetalRenderer.drawPendingFrame(to:)` 链路。

## 3. 阶段 2 完成后的真实变化

修改前：

```swift
// 路径: iOS 平台帧源装配 | 函数: iOSDisplayLinkFrameDriver.start(), iOSViewController.loadView()
// 修改前功能: iOS 端帧驱动和宿主视图之间没有 macOS 那样显式的 attach 语义，因此两平台在“帧源依附于谁”这件事上仍然不对称。
// 结果: iOS 的 CADisplayLink 节拍来源与真实宿主窗口/屏幕之间缺少明确的绑定点。
```

修改后：

```swift
// 路径: iOS 平台帧源装配 | 函数: iOSDisplayLinkFrameDriver.attach(to:), iOSViewController.loadView(), iOSViewController.viewDidAppear(_:)
// 修改后功能: iOS 端现在和 macOS 一样，先显式 attach 宿主，再启动或恢复 frameDriver，并能在视图真正入窗后刷新宿主屏幕配置。
// 结果: 两平台在帧源宿主语义上完成对齐，阶段 2 的“平台帧源不对称”缺口被补上。
```

变更说明：

- 这一步是阶段 2 的装配与帧源对齐，不是阶段 3 的生命周期收口。
- 所以当前没有去处理“后台 / 失焦 / 尺寸为零时清掉 pending frame”的问题；那些仍然留在后续阶段。

## 4. 本轮验证结果

```bash
# 路径: 工作区验证 | 函数: ReadLints、xcodebuild
# 功能说明: 下面记录的是本轮阶段 2 改动完成后执行过的验证结果摘要。
ReadLints(paths: [
  "GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift",
  "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"
]) -> No linter errors found.

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
-> BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
-> BUILD SUCCEEDED
```

## 5. 未改动但与本阶段有关的事实

- `GameEngine_Ver_2/Platform/macOS/macOSViewController.swift` 在本轮没有变更，因为它在更早的实现里就已经有 `frameDriver.attach(to: gameView)`。
- `GameEngine_Ver_2/Runtime/GameRuntime.swift` 在本轮没有变更，因为阶段 2 的要求是“保持输入采样 -> engine.update -> 发布 render snapshot -> 调用 frame renderers 的顺序不变”，当前实现已经满足这一点。
