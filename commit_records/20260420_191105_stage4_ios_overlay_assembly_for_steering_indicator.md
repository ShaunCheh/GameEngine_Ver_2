# 20260420_191105_stage4_ios_overlay_assembly_for_steering_indicator

## 记录范围

- 本文件如实记录 `@.cursor/plans/方向弧hud计划_672eb3b6.plan.md` 的“阶段 4：接入 iOS overlay 装配与绘制层级”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_191105` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild` 与模拟器安装/启动结果，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `1` 个文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
- 本轮**没有**修改 `CombinedMetalFrameDrawer`、`SteeringIndicatorMetalPipeline`、`SteeringIndicatorMetalRenderer` 或 shader 文件，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段4记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动只集中在 iOS 组装层这 1 个文件。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
```

```bash
# 文件路径: 本轮阶段4差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"
# 功能说明: 统计阶段4在已跟踪文件上的实际增量规模。
 GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 13 +++++++++++++
 1 file changed, 13 insertions(+)
```

从当前 changes 看，这一轮并不是继续补 renderer/pipeline/shader，而是把前面已经 compile-ready 的 steering indicator overlay 正式接进 iOS Metal 装配链。

也就是说，这次修改解决的是：

- iOS 运行时由谁实例化 `SteeringIndicatorMetalRenderer`
- 它在 `combinedMetalOverlayRenderers` 中的绘制层级排在什么位置
- 它在 `runtime.addFrameRenderer(...)` 的注册顺序如何与 overlay 数组保持一致

## 1. `iOSViewController.swift`：新增 `steeringIndicatorMetalRenderer` lazy 属性

在修改前，`iOSViewController` 只会 lazy 创建两类 overlay renderer：

- `VirtualControlsMetalRenderer`
- `RaceHUDMetalRenderer`

也就是说，虽然阶段3已经有了 `SteeringIndicatorMetalRenderer` 类型，但 iOS 装配层还没有任何地方去构造它。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: virtualControlsMetalRenderer / raceHUDMetalRenderer
// 修改前功能: iOS 装配层只会创建虚拟控件 overlay 和 race HUD overlay，还不会实例化 steering indicator renderer。
private lazy var virtualControlsMetalRenderer: VirtualControlsMetalRenderer? = {
    guard virtualControlsRenderMode == .metal,
          let device = gameView.metalDevice else {
        return nil
    }

    return VirtualControlsMetalRenderer(device: device)
}()

private lazy var raceHUDMetalRenderer: RaceHUDMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }

    return RaceHUDMetalRenderer(device: device)
}()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: virtualControlsMetalRenderer / steeringIndicatorMetalRenderer / raceHUDMetalRenderer
// 修改后功能: iOS 装配层新增 steeringIndicatorMetalRenderer 的 lazy 构造入口，与现有 overlay renderer 一样基于 gameView.metalDevice 实例化。
private lazy var virtualControlsMetalRenderer: VirtualControlsMetalRenderer? = {
    guard virtualControlsRenderMode == .metal,
          let device = gameView.metalDevice else {
        return nil
    }

    return VirtualControlsMetalRenderer(device: device)
}()

private lazy var steeringIndicatorMetalRenderer: SteeringIndicatorMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }

    return SteeringIndicatorMetalRenderer(device: device)
}()

private lazy var raceHUDMetalRenderer: RaceHUDMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }

    return RaceHUDMetalRenderer(device: device)
}()
```

这一步的关键点是：

1. steering indicator 的实例化责任明确落在 iOS 装配层，而不是 runtime 或 combined drawer。
2. 它沿用了现有 overlay renderer 的构造方式，不新开设备获取或宿主视图旁路。
3. 阶段4只做“接线”，没有改它的内部渲染逻辑。

## 2. `iOSViewController.swift`：把 steering indicator 接入 overlay 绘制层级

在修改前，`combinedMetalOverlayRenderers` 的顺序只有：

1. `virtualControlsMetalRenderer`
2. `raceHUDMetalRenderer`

这样即使后面实例化了 steering indicator renderer，也不会被 `CombinedMetalFrameDrawer` 编码进去。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: combinedMetalOverlayRenderers
// 修改前功能: overlay 顺序只有虚拟控件和 race HUD，steering indicator 尚未纳入 combined drawer 的 overlay 数组。
private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    if let raceHUDMetalRenderer {
        renderers.append(raceHUDMetalRenderer)
    }
    return renderers
}()
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: combinedMetalOverlayRenderers
// 修改后功能: steering indicator 被纳入 combined drawer 的 overlay 队列，并固定在虚拟控件之上、race HUD 之下。
private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    if let steeringIndicatorMetalRenderer {
        renderers.append(steeringIndicatorMetalRenderer)
    }
    if let raceHUDMetalRenderer {
        renderers.append(raceHUDMetalRenderer)
    }
    return renderers
}()
```

这里真正冻结下来的，是阶段4计划里要求的层级顺序：

- `VirtualControlsMetalRenderer`
- `SteeringIndicatorMetalRenderer`
- `RaceHUDMetalRenderer`

这意味着：

1. 方向弧不会被 3D scene 压住，因为它已经进入 overlay pass。
2. 它的绘制层级高于虚拟控件之前的场景内容，但低于 race HUD。
3. 后续如果 HUD 面板或按钮要盖住方向弧，当前顺序已经为此预留好了空间。

## 3. `iOSViewController.swift`：同步 runtime renderer 注册顺序

只把 steering indicator 放进 `combinedMetalOverlayRenderers` 还不够，因为它还需要在 runtime 每帧阶段拿到 `renderFrame(_:)` 回调，缓存 pending frame。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: loadView()
// 修改前功能: runtime 只会注册 virtual controls renderer 与 race HUD renderer，不会给 steering indicator renderer 分发 frame snapshot。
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
    if let raceHUDMetalRenderer {
        runtime.addFrameRenderer(raceHUDMetalRenderer)
    }
    gameView.metalFrameDrawer = combinedMetalFrameDrawer
    runtime.addFrameRenderer(combinedMetalFrameDrawer)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: loadView()
// 修改后功能: runtime 注册顺序与 combined overlay 顺序保持一致，让 steering indicator renderer 能在 combined drawer 编码前先缓存当前帧的 snapshot。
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
    if let steeringIndicatorMetalRenderer {
        runtime.addFrameRenderer(steeringIndicatorMetalRenderer)
    }
    if let raceHUDMetalRenderer {
        runtime.addFrameRenderer(raceHUDMetalRenderer)
    }
    gameView.metalFrameDrawer = combinedMetalFrameDrawer
    runtime.addFrameRenderer(combinedMetalFrameDrawer)
}
```

这一改动的实际作用是：

1. steering indicator renderer 会像其他 overlay renderer 一样，在 `CombinedMetalFrameDrawer` 请求编码之前先缓存当前帧数据。
2. runtime 注册顺序和 overlay 数组顺序保持一致，避免“注册顺序”和“最终绘制顺序”分叉。
3. 阶段4只修改了 iOS 装配层，不需要改 `CombinedMetalFrameDrawer` 本身。

## 4. 阶段4明确没有做的事

这次修改**没有**进入下面这些层：

- `CombinedMetalFrameDrawer`
- `SteeringIndicatorMetalRenderer`
- `SteeringIndicatorMetalPipeline`
- `SteeringIndicator.metal`
- `RaceHUDMetalRenderer`

也就是说，本阶段只把阶段3已经补齐的 steering indicator Metal 渲染链接进 iOS 装配层，严格停在计划里的阶段4边界，没有再改渲染实现本身。

## 5. 验证结果

### 5.1 静态检查

```bash
# 文件路径: 阶段4相关文件的静态检查摘要
# 函数/命令: ReadLints
# 功能说明: 检查本轮实际修改的 iOSViewController 是否引入新的 lints。
ReadLints(
  GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
)
=> No linter errors found.
```

### 5.2 编译回归

```bash
# 文件路径: 阶段4的构建验证摘要
# 函数/命令: xcodebuild
# 功能说明: 验证 steering indicator 接入 iOS overlay 装配后，macOS / iOS Debug 目标仍可编译通过。
xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮构建日志里仍能看到一些已有 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在本轮修改前已经存在，不是这次阶段4的 iOS 装配改动引入的问题。

### 5.3 最小运行验证

```bash
# 文件路径: 阶段4的 iOS 模拟器运行验证摘要
# 函数/命令: xcrun simctl uninstall/install/launch
# 功能说明: 重新安装并启动 iOS 模拟器中的 app，确认 steering indicator 接入装配层后运行时没有在启动阶段炸掉。
xcrun simctl uninstall 044D7F0E-9188-4A5F-8585-FA072F2FF30F shaunyu.GameEngine-Ver-2 || true
xcrun simctl install 044D7F0E-9188-4A5F-8585-FA072F2FF30F "/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Products/Debug-iphonesimulator/GameEngine_Ver_2.app"
xcrun simctl launch 044D7F0E-9188-4A5F-8585-FA072F2FF30F shaunyu.GameEngine-Ver-2
=> shaunyu.GameEngine-Ver-2: 84204
```

这一步只能证明：

- iOS 模拟器里的安装与启动成功
- 装配层没有在 app 启动阶段直接崩掉

但它**还不等同于**完整的画面视觉验收；后续如果要确认方向弧的实际位置、透明度和游标移动方向，还需要继续做更具体的运行时观察。

## 6. 结论

这次阶段4的实质不是修改方向弧的绘制算法，而是把它正式接进 iOS 的 overlay 组合链：

- **已完成**
  - 在 `iOSViewController` 中新增 `steeringIndicatorMetalRenderer`
  - 把它接入 `combinedMetalOverlayRenderers`
  - 固定 overlay 顺序为“虚拟控件 -> 方向弧 -> race HUD”
  - 同步 runtime 的 `addFrameRenderer(...)` 注册顺序
  - 完成 lints、macOS build、iOS build 与最小模拟器启动回归

- **本轮没有做**
  - 没有改 `CombinedMetalFrameDrawer`
  - 没有改 steering indicator 的渲染实现
  - 没有改 shader
  - 没有做完整的视觉位置验收
  - 没有提交代码

到生成本记录前，工作区里与本轮阶段4直接相关的 changes 仍然只有这 `1` 个代码文件；生成本记录后，本文件会作为新的 `commit_records` 条目额外出现。

## 7. 生成记录后的工作区状态

```bash
# 文件路径: 生成本记录文件后的工作区状态
# 函数/命令: git status --short
# 功能说明: 如实保留新增本记录后，工作区出现的额外未跟踪 markdown 条目。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
?? commit_records/20260420_191105_stage4_ios_overlay_assembly_for_steering_indicator.md
```
