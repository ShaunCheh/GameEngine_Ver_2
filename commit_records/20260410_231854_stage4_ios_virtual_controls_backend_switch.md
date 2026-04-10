# 20260410_231854_stage4_ios_virtual_controls_backend_switch

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal手柄方案二_5468e288.plan.md` 的“阶段 4：接入 iOS 装配层的后端切换，并将默认值切到 `.metal`”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成 iOS 装配层的 `.uiView` / `.metal` 切换接线，以及 `MetalRenderer` 的启用开关接入；没有进入阶段 5 的清理与手动 smoke test。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift"
# 功能说明: 下面是生成本记录前，与阶段 4 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
```

## 1. `iOSViewController.swift` 新增 `virtualControlsRenderMode`，并把默认值切到 `.metal`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: iOSViewController 属性定义
// 功能说明: 修改前 iOS 装配层还没有渲染后端模式配置，UIView 手柄路径是固定装配。
final class iOSViewController: UIViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var metalRenderer = MetalRenderer(
        deviceProvider: gameView,
        drawScheduler: gameView
    )
    private let virtualControlsOverlayView = UIViewVirtualControlsOverlayView()
    private lazy var virtualControlsRenderer = UIViewVirtualControlsRenderer(overlayView: virtualControlsOverlayView)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: iOSViewController 属性定义 / init(virtualControlsRenderMode:)
// 功能说明: 新增后端切换配置，并把默认值翻到 `.metal`；UIView backend 改成仅在 `.uiView` 模式下才构建。
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var metalRenderer = MetalRenderer(
        deviceProvider: gameView,
        drawScheduler: gameView
    )
    private lazy var virtualControlsOverlayView: UIViewVirtualControlsOverlayView? = {
        guard virtualControlsRenderMode == .uiView else {
            return nil
        }

        return UIViewVirtualControlsOverlayView()
    }()
    private lazy var virtualControlsRenderer: UIViewVirtualControlsRenderer? = {
        guard let virtualControlsOverlayView else {
            return nil
        }

        return UIViewVirtualControlsRenderer(overlayView: virtualControlsOverlayView)
    }()

    init(virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal) {
        self.virtualControlsRenderMode = virtualControlsRenderMode
        super.init(nibName: nil, bundle: nil)
    }
}
```

变更说明：

- 这一步把“切换使用哪套虚拟手柄后端”的决策正式放回 `Platform/iOS` 装配层。
- 默认值现在是 `.metal`，符合计划中“本阶段末尾再翻到 `.metal`”的要求。
- `UIView` backend 变成了按需懒创建，不再是无条件存在的固定路径。

## 2. `iOSViewController.loadView()` 改为按模式接入 `UIView` 或 `Metal` 后端

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: loadView()
// 功能说明: 修改前无论如何都会注册 UIView backend，并总是安装 overlay view。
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
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: loadView()
// 功能说明: 修改后在装配阶段按模式选择后端；`.metal` 模式启用 Metal 手柄并跳过 UIView overlay，`.uiView` 模式继续走原有 UIView backend。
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

- `MetalRenderer` 仍然始终注册为场景 onscreen renderer，但虚拟手柄 overlay 是否启用，已经改由模式控制。
- `UIViewVirtualControlsRenderer` 现在只有在 `.uiView` 模式下才会加入 `runtime`。
- 这一步正是阶段 4 的核心：后端切换开始真正影响装配结果。

## 3. `iOSViewController` 的 overlay 安装逻辑改为按需执行

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: installVirtualControlsOverlay()
// 功能说明: 修改前会无条件把 UIView overlay 作为子视图盖到 gameView 上。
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
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: installVirtualControlsOverlayIfNeeded()
// 功能说明: 修改后只有在 `.uiView` 模式下存在 overlay view 时，才会把其安装到 gameView 上。
private func installVirtualControlsOverlayIfNeeded() {
    guard let virtualControlsOverlayView else {
        return
    }

    virtualControlsOverlayView.translatesAutoresizingMaskIntoConstraints = false
    gameView.addSubview(virtualControlsOverlayView)
    NSLayoutConstraint.activate([
        virtualControlsOverlayView.leadingAnchor.constraint(equalTo: gameView.leadingAnchor),
        virtualControlsOverlayView.trailingAnchor.constraint(equalTo: gameView.trailingAnchor),
        virtualControlsOverlayView.topAnchor.constraint(equalTo: gameView.topAnchor),
        virtualControlsOverlayView.bottomAnchor.constraint(equalTo: gameView.bottomAnchor)
    ])
}
```

变更说明：

- 这一步让 `.metal` 模式下不会再额外创建并覆盖一个 `UIView` overlay。
- `.uiView` 模式保持旧行为不变，只是从“总是安装”变成“需要时安装”。

## 4. `MetalRenderer.swift` 新增虚拟手柄 Metal overlay 的启用开关

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: invalidatePendingFrame()
// 功能说明: 修改前 MetalRenderer 已经持有 VirtualControlsMetalPipeline，但外部还没有正式的启用开关可供 iOS 装配层切换。
func invalidatePendingFrame() {
    pendingFrame = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: setVirtualControlsOverlayEnabled(_:)
// 功能说明: 修改后 iOS 装配层可以显式开启/关闭 Metal 手柄 overlay，从而在 `.metal` 与 `.uiView` 后端之间切换而不改变单一 presenter 结构。
func invalidatePendingFrame() {
    pendingFrame = nil
}

func setVirtualControlsOverlayEnabled(_ isEnabled: Bool) {
    virtualControlsMetalPipeline.setEnabled(isEnabled)
}
```

变更说明：

- 这里没有把切换逻辑下沉到 runtime 或输入语义层，而是保持为装配层触发的能力开关。
- `MetalRenderer` 仍然只承担单次 host-owned draw pass 的编码与 present，不承担“选择哪套 UI backend”的策略决策。

## 5. 本阶段没有修改但被真正接线使用的切换枚举

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSVirtualControlsRenderMode.swift
// 函数名: 不适用（枚举定义）
// 功能说明: 本轮没有改这个文件，但阶段 4 开始真正使用这个枚举作为 iOS 装配层的后端切换入口。
#if os(iOS)
enum iOSVirtualControlsRenderMode {
    case metal
    case uiView
}
#endif
```

说明：

- 阶段 0 先把枚举占住了位置。
- 到阶段 4，这个枚举才第一次真正进入运行时装配逻辑。

## 结果总结

- `iOSViewController` 现在已经支持 `.metal` / `.uiView` 两套虚拟手柄后端切换。
- 默认模式已从原来的 `UIView` 固定路径翻转为 `.metal`。
- `.metal` 模式下不再创建 `UIView` overlay，也不再注册 `UIViewVirtualControlsRenderer`。
- `.uiView` 模式下仍可保留旧行为，继续作为 fallback backend。
- `MetalRenderer` 新增了 `setVirtualControlsOverlayEnabled(_:)`，把 Metal 手柄启用权交给 iOS 装配层控制。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 4 修改后，iOS 路径编译通过，说明默认切到 `.metal` 后的装配逻辑和 Metal 开关接线没有破坏构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 4 修改后，macOS 路径也编译通过，说明共享 MetalRenderer 改动没有引入平台回归。
# 结果: BUILD SUCCEEDED
```

补充验证：

- `ReadLints` 针对 `iOSViewController.swift` 与 `MetalRenderer.swift` 返回 `No linter errors found.`。
