# 20260410_181744_stage0_virtual_controls_backend_boundaries

## 记录范围

- 本文件如实记录 `@.cursor/plans/metal手柄方案二_5468e288.plan.md` 的“阶段 0：收敛命名和文件边界”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、新建文件的当前源码，以及本轮构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“命名与归属骨架到位”，没有进入阶段 1 的实现迁移，也没有进入阶段 2 的 Metal 数据通路改造。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 0 直接相关的当前 changes。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
?? GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
?? GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
?? GameEngine_Ver_2/Platform/iOS/iOSVirtualControlsRenderMode.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
```

## 1. 新增 `iOSVirtualControlsRenderMode.swift`，先固定 iOS 层切换枚举的归属

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSVirtualControlsRenderMode.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；`.metal` / `.uiView` 的最终切换枚举还没有在 Platform/iOS 层固定下来。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSVirtualControlsRenderMode.swift
// 函数/作用域: 不适用（枚举定义）
// 修改后功能: 先把 iOS 层虚拟手柄渲染模式的目标命名与归属固定到 Platform/iOS。
#if os(iOS)
enum iOSVirtualControlsRenderMode {
    case metal
    case uiView
}
#endif
```

变更说明：

- 这一步只是把“切换入口应该放在 iOS 装配层”这个边界落实成代码骨架。
- 当前还没有在 `iOSViewController` 中真正接入这个枚举；那是阶段 4 的工作。

## 2. 新增 `UIViewVirtualControlsOverlayView.swift`，固定 UIKit overlay 的最终名字

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；iOS 装配层还没有自己的最终 overlay 类型名。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: 不适用（类型别名定义）
// 修改后功能: 阶段 0 先用 typealias 固定 iOS-facing 名字，保留旧实现体不动，阶段 1 再正式迁移实现。
#if os(iOS)
// Stage 0 fixes the final iOS-facing type name without moving the
// existing implementation body yet. Stage 1 will move it here.
typealias UIViewVirtualControlsOverlayView = VirtualControlsOverlayView
#endif
```

变更说明：

- 这里没有迁移 `UIView` 代码实现，只是把最终命名占住。
- 真实实现体仍然留在 `GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift`。

## 3. 新增 `UIViewVirtualControlsRenderer.swift`，固定 UIKit renderer 的最终名字

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；iOS 装配层还没有自己的最终 renderer 类型名。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsRenderer.swift
// 函数/作用域: 不适用（类型别名定义）
// 修改后功能: 阶段 0 先让 iOS 装配改用最终名字，阶段 1 再把实现体真正搬到 Platform/iOS。
#if os(iOS)
// Stage 0 fixes the final iOS-facing type name without moving the
// existing implementation body yet. Stage 1 will move it here.
typealias UIViewVirtualControlsRenderer = VirtualControlsRenderer
#endif
```

变更说明：

- 这一步同样没有改变渲染行为，只是把调用层的命名改到最终形态。
- 这样后续阶段迁移实现时，不需要再回头改装配点。

## 4. 新增 `VirtualControlsMetalPipeline.swift`，预留 Metal backend 的最终归属点

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；Metal 虚拟手柄 backend 还没有在 Runtime/Rendering/Metal 下建立明确落点。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: 不适用（类型占位）
// 修改后功能: 阶段 0 只先占住 Metal backend 的最终文件位置；具体 GPU 编码实现留到阶段 3。
// Stage 0 reserves the Metal virtual-controls backend ownership point.
// Stage 3 adds the real encoding implementation here.
@MainActor
final class VirtualControlsMetalPipeline {
}
```

变更说明：

- 这不是功能实现，只是把“Metal backend 属于 `Runtime/Rendering/Metal/`”明确成代码结构。
- 当前类仍为空，不参与任何运行时路径。

## 5. `iOSViewController.swift` 的装配引用切换到最终命名，但行为保持不变

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: iOSViewController 属性装配
// 修改前功能: iOS 装配层直接依赖旧名字 `VirtualControlsOverlayView` / `VirtualControlsRenderer`。
private let virtualControlsOverlayView = VirtualControlsOverlayView()
private lazy var virtualControlsRenderer = VirtualControlsRenderer(overlayView: virtualControlsOverlayView)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: iOSViewController 属性装配
// 修改后功能: 装配层开始使用最终 iOS-facing 类型名，但底层实现仍然通过阶段 0 的 typealias 指向旧实现，因此行为不变。
private let virtualControlsOverlayView = UIViewVirtualControlsOverlayView()
private lazy var virtualControlsRenderer = UIViewVirtualControlsRenderer(overlayView: virtualControlsOverlayView)
```

变更说明：

- 这一步严格对应 `git diff -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"` 的实际内容。
- 当前 `loadView()`、`runtime.addFrameRenderer(...)`、`installVirtualControlsOverlay()` 都没有变，所以现有 `UIView` 手柄路径仍然是原来的执行方式。

## 6. 本轮没有改动但被阶段 0 明确锁定的内容

```swift
// 文件路径: GameEngine_Ver_2/Runtime/UI/VirtualControlsRenderer.swift
// 函数/作用域: VirtualControlsOverlayView / VirtualControlsRenderer
// 说明: 本轮没有修改这里的实现体；阶段 0 只是通过 Platform/iOS 下的新命名文件把最终边界先固定下来。
// 说明: 阶段 1 才会把这里的 UIView backend 实现正式迁移到 Platform/iOS。
```

说明：

- 这条记录很重要，因为它解释了为什么本轮新增的是 `typealias`，而不是直接移动实现。
- 这样做的目的是严格遵守阶段 0 的范围：先固定命名与归属，不提前进入实现迁移。

## 结果总结

- `Platform/iOS` 已经有了最终想要的三个 iOS-facing 名字：
  - `iOSVirtualControlsRenderMode`
  - `UIViewVirtualControlsOverlayView`
  - `UIViewVirtualControlsRenderer`
- `Runtime/Rendering/Metal` 已经有了 `VirtualControlsMetalPipeline` 的最终落点。
- `iOSViewController` 已经切换为使用最终命名，因此后续阶段不会再改这处装配点的调用名字。
- 当前行为没有变化，因为 `UIView` backend 仍然通过 typealias 指向旧实现。

## 验证结果

```bash
# 文件路径: 工程构建验证
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 0 改动后，iOS 工程构建通过，说明新增骨架文件与装配命名切换未破坏编译。
# 结果: BUILD SUCCEEDED
```
