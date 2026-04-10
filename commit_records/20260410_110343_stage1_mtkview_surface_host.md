# 20260410_110343_stage1_mtkview_surface_host

## 记录范围

- 本文件如实记录“实施阶段 1”后工作区里的本轮代码改动。
- 记录内容参考了当前 `git status --short -- ...`、相关文件的 `git diff`、修改后的源码与本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是把 iOS/macOS 两侧 `GameView` 升级成真正的 `MTKView` 宿主，同时保持现有输入、焦点、生命周期与 `RenderSurfaceProviding` 链路不回退。
- 这次修改没有接入 `MTKViewDelegate`，没有让 `MTKView` 自己驱动 `engine.update()`，也没有开始真正的 `MetalRenderer` 绘制。

## 当前改动概览

- 修改文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSGameView.swift`
  - `GameEngine_Ver_2/Platform/macOS/macOSGameView.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Platform/iOS/iOSGameView.swift" "GameEngine_Ver_2/Platform/macOS/macOSGameView.swift"
# 功能说明: 下面是生成本记录前，与阶段 1 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Platform/iOS/iOSGameView.swift
 M GameEngine_Ver_2/Platform/macOS/macOSGameView.swift
```

## 1. iOS `GameView` 从 `UIView` 升级为 `MTKView` 宿主

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: init(runtime:), required init(coder:)
// 修改前功能: iOSGameView 只是普通 UIView，承担输入与 surface 快照职责，但本身不是 Metal drawable 宿主。
#if os(iOS)
import UIKit

final class iOSGameView: UIView, RenderSurfaceProviding {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        backgroundColor = .systemBackground
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/iOS/iOSGameView.swift | 函数: init(runtime:), configureMetalSurface(), required init(coder:)
// 修改后功能: iOSGameView 改为 MTKView 宿主，初始化时绑定默认 Metal 设备并配置基础 surface 参数，同时保留原有输入与焦点职责。
#if os(iOS)
import MetalKit
import UIKit

final class iOSGameView: MTKView, RenderSurfaceProviding {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())

        configureMetalSurface()
        backgroundColor = .systemBackground
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("iOSGameView requires a Metal device to host an MTKView surface")
        }

        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
    }
```

变更说明：

- `iOSGameView` 的继承层级从 `UIView` 切到了 `MTKView`，这是阶段 1 的核心落点。
- `super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())` 让 view 从一开始就是可承载 `Metal` drawable 的宿主。
- 新增 `configureMetalSurface()`，显式固定第一版 surface 基础参数：
  - `framebufferOnly = true`
  - `autoResizeDrawable = true`
  - `enableSetNeedsDisplay = false`
  - `isPaused = true`
  - `colorPixelFormat = .bgra8Unorm_srgb`
- `required init(coder:)` 从可失败初始化器改成非可失败初始化器，这是为了匹配 `MTKView` 的初始化器签名要求，不是额外功能扩展。
- 现有触摸、按键、焦点和 `currentRenderSurfaceSnapshot()` 逻辑没有被删除，说明这一步只是升级宿主，不是重写输入系统。

## 2. macOS `GameView` 从 `NSView` 升级为 `MTKView` 宿主

修改前：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: init(runtime:), required init(coder:)
// 修改前功能: macOSGameView 是普通 NSView，通过 wantsLayer/layer 背景色充当显示宿主，但不具备 MTKView 的 drawable 能力。
#if os(macOS)
import AppKit

final class macOSGameView: NSView, RenderSurfaceProviding {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Platform/macOS/macOSGameView.swift | 函数: init(runtime:), configureMetalSurface(), required init(coder:)
// 修改后功能: macOSGameView 改为 MTKView 宿主，初始化时绑定默认 Metal 设备并配置基础 surface 参数，同时保留鼠标、键盘、焦点与 tracking area 行为。
#if os(macOS)
import AppKit
import MetalKit

final class macOSGameView: MTKView, RenderSurfaceProviding {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())

        configureMetalSurface()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("macOSGameView requires a Metal device to host an MTKView surface")
        }

        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
        clearColor = MTLClearColor(
            red: 0.11,
            green: 0.11,
            blue: 0.12,
            alpha: 1
        )
    }
```

变更说明：

- `macOSGameView` 的宿主类型从 `NSView` 切到 `MTKView`，并删除了旧的 `wantsLayer` / `layer?.backgroundColor` 路径。
- 新的 `Metal` surface 基础配置和 iOS 侧保持一致，避免两边未来 renderer 接入时出现宿主参数不一致。
- macOS 额外设置了 `clearColor`，用于给第一版 surface 一个明确的默认背景色。
- `required init(coder:)` 同样改成非可失败初始化器，以匹配 `MTKView` 的 API 约束。
- 现有 `updateTrackingAreas()`、鼠标、滚轮、键盘和焦点处理代码保持不变，说明这一步没有破坏桌面侧输入宿主职责。

## 3. 与阶段 1 相关但本轮实际没有改动的部分

- [计划文件](.cursor/plans/metal三角形接入计划_ff64a302.plan.md) 中阶段 1 提到的 `ViewController` 装配层，本轮没有实际改动。
- 原因是现有 `iOSViewController` / `macOSViewController` 对 `GameView` 的装配方式在切换为 `MTKView` 后仍然兼容，当前阶段不需要为了“宿主升级”额外修改控制器。
- `GameEngine_Ver_2.xcodeproj/project.pbxproj` 本轮也没有改动；当前工程在 Swift 侧 `import MetalKit` 后即可通过构建。
- `Runtime` 主循环、`FrameDriver`、`RenderSurfaceSnapshot`、`PresentationState`、`MetalRenderer` 本轮均未新增逻辑。

## 4. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(iOSGameView.swift, macOSGameView.swift)
# 功能说明: 检查阶段 1 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS app target 在宿主视图切换为 MTKView 后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在宿主视图切换为 MTKView 后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 1 的核心目标：把 iOS/macOS 两侧 `GameView` 升级成真正的 `MTKView` 宿主。
- 本轮改动严格停留在平台宿主层，没有提前引入 `MTKViewDelegate`、`MetalRenderer` 实现或真实 draw/present 流程。
- 输入、焦点、生命周期与 `RenderSurfaceProviding` 仍保留在原宿主对象上，为后续阶段 2 的 `PresentationState` 扩展和阶段 5 的 `MetalRenderer` 接入留出了正确边界。
