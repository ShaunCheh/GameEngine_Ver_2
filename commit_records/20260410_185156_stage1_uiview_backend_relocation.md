# 20260410_185156_stage1_uiview_backend_relocation

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal手柄方案二_5468e288.plan.md` 的“阶段 1：完成 UIView backend 搬家，但保持行为完全不变”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成 `UIView` 虚拟手柄实现体从 `Runtime/UI` 向 `Platform/iOS` 的迁移，没有进入阶段 2 的 Metal 数据通路改造，也没有接入 `.metal` / `.uiView` 枚举切换。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift" "GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift" "GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift"
# 功能说明: 下面是生成本记录前，与阶段 1 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
 D GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift
```

## 1. `UIViewVirtualControlsOverlayView.swift` 从 `typealias` 占位改为真实 `UIView` 实现

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数名: 不适用（文件级类型定义）
// 修改前功能: 阶段 0 这里只是占位；iOS 层最终命名已固定，但真实 overlay 实现仍在 Runtime/UI。
#if os(iOS)
// Stage 0 fixes the final iOS-facing type name without moving the
// existing implementation body yet. Stage 1 will move it here.
typealias UIViewVirtualControlsOverlayView = VirtualControlsOverlayView
#endif
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数名: draw(_:) / drawJoystick(layout:) / drawButtons(layout:)
// 修改后功能: 这里现在承载真实的 UIView overlay 实现，保留原有摇杆和按钮绘制逻辑，仅改变代码归属。
#if os(iOS)
import UIKit

@MainActor
final class UIViewVirtualControlsOverlayView: UIView {
    var state: VirtualControlsState = .disabled {
        didSet {
            let shouldHide = !state.isEnabled || state.layout == nil
            if isHidden != shouldHide {
                isHidden = shouldHide
            }

            guard oldValue != state else {
                return
            }

            setNeedsDisplay()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isHidden = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    override func draw(_ rect: CGRect) {
        guard let layout = state.layout else {
            return
        }

        drawJoystick(layout: layout)
        drawButtons(layout: layout)
    }

    // ... 保持原有摇杆底座、摇杆 knob、按钮圆形和 A/B 文本绘制逻辑 ...
}
#endif
```

变更说明：

- 这一步不是重写 `UIView` 手柄，而是把原本在 `Runtime/UI` 下的真实 `UIView` 绘制实现整体迁到 `Platform/iOS`。
- `state` 更新、`isHidden` 切换、`setNeedsDisplay()`、摇杆/按钮绘制逻辑都保持原样。
- 因此这一改动的本质是“代码归属修正”，不是“行为变更”。

## 2. `UIViewVirtualControlsRenderer.swift` 从 `typealias` 占位改为真实 runtime renderer 实现

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数名: 不适用（文件级类型定义）
// 修改前功能: 阶段 0 这里只是占位；最终名字已固定，但真实 renderer 实现仍在 Runtime/UI。
#if os(iOS)
// Stage 0 fixes the final iOS-facing type name without moving the
// existing implementation body yet. Stage 1 will move it here.
typealias UIViewVirtualControlsRenderer = VirtualControlsRenderer
#endif
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数名: renderFrame(_:)
// 修改后功能: 这里现在承载真实的 UIView backend renderer，把 RuntimeFrameContext 里的 virtualControls 状态继续推送给 overlay view。
#if os(iOS)
@MainActor
final class UIViewVirtualControlsRenderer: RuntimeFrameRenderer {
    private weak var overlayView: UIViewVirtualControlsOverlayView?

    init(overlayView: UIViewVirtualControlsOverlayView) {
        self.overlayView = overlayView
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard let overlayView else {
            return
        }

        if context.presentation?.isVisible == true {
            overlayView.state = context.virtualControls ?? .disabled
        } else {
            overlayView.state = .disabled
        }
    }
}
#endif
```

变更说明：

- 这里保留了原有 renderer 的职责边界：只消费 `RuntimeFrameContext`，把状态写给 overlay view。
- `presentation?.isVisible` 为 `false` 时回落到 `.disabled` 的行为完全没变。
- 变化点只有实现文件的位置和最终类型名，不涉及输入语义和运行时调度逻辑。

## 3. 删除 `Runtime/UI/VirtualControlsRenderer.swift`，移除 runtime 目录里的 UIKit 实现

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift
// 函数名: draw(_:) / drawJoystick(layout:) / drawButtons(layout:) / renderFrame(_:)
// 修改前功能: 该文件同时承载了 UIView overlay 和 RuntimeFrameRenderer，两者都属于 iOS UIKit backend 的真实实现。
#if os(iOS)
import UIKit

@MainActor
final class VirtualControlsOverlayView: UIView {
    // ... 原有 overlay 实现 ...
}

@MainActor
final class VirtualControlsRenderer: RuntimeFrameRenderer {
    // ... 原有 renderer 实现 ...
}
#endif
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift
// 函数名: 不适用（文件已删除）
// 修改后功能: 该文件已从 Runtime/UI 中移除；UIKit backend 的真实实现改由 Platform/iOS 下的
// `UIViewVirtualControlsOverlayView.swift` 和 `UIViewVirtualControlsRenderer.swift` 分别承载。
```

变更说明：

- 这一步完成了阶段 1 的核心目标：runtime 目录不再混入具体的 `UIKit` 虚拟手柄实现。
- 删除不是功能删除，而是“同一实现职责已经在 `Platform/iOS` 有了新归属”，因此旧文件被移除。

## 4. 本轮未改但行为保持不变的装配点

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数名: loadView()
// 功能说明: 本轮没有修改这段装配逻辑；overlay 安装与 renderer 注册路径保持不变，因此阶段 1 只修正归属，不改变行为。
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

说明：

- 正因为这处装配逻辑没有变化，所以阶段 1 实现迁移后，现有 `UIView` 手柄路径仍按原方式运行。
- 也就是说，这一阶段验证的是“代码搬家后行为保持不变”，而不是“渲染路径发生变化”。

## 结果总结

- `UIView` overlay 的真实实现已经落到 `GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift`。
- `UIView` renderer 的真实实现已经落到 `GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift`。
- `GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift` 已删除，runtime 目录不再承载 `UIKit` backend 实现。
- `iOSViewController` 的装配行为未变，因此本阶段实现的是“归属迁移”，不是“功能变更”。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 1 修改后，iOS 路径编译通过，说明 UIView backend 迁移没有破坏 iOS 装配和编译。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 1 修改后，macOS 路径也编译通过，说明把 UIKit backend 从 Runtime/UI 搬到 Platform/iOS 没有破坏共享 target。
# 结果: BUILD SUCCEEDED
```

补充验证：

- `ReadLints` 针对 `UIViewVirtualControlsOverlayView.swift`、`UIViewVirtualControlsRenderer.swift`、`iOSViewController.swift` 返回 `No linter errors found.`。
