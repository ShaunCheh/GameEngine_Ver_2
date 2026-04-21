# 20260421_155218_stage4_driving_input_hud_renderer_and_ios_assembly

## 记录范围

- 本文件如实记录 `@.cursor/plans/驾驶输入hud_9ab87322.plan.md` 的“阶段4：迁移 renderer 与 iOS overlay 组装”实施后，当前工作区里实际保留下来的源码改动与验证结果。
- 文件名前缀时间戳 `20260421_155218` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `2` 个文件：
  - `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录阶段4源码修改在生成 markdown 记录前的真实工作树状态；当前是 1 个已跟踪的 iOS 组装文件被修改，另有 1 个新的 renderer 文件处于未跟踪状态。
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift
```

```bash
# 文件路径: 项目根目录（阶段4源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift"
# 功能说明: 统计本轮阶段4里已跟踪文件的差异规模。由于 `DrivingInputHUDMetalRenderer.swift` 目前仍是未跟踪新文件，这个统计只覆盖了已跟踪的 iOSViewController 改动。
 GameEngine_Ver_2/Platform/iOS/iOSViewController.swift | 12 ++++++------
 1 file changed, 6 insertions(+), 6 deletions(-)
```

从当前 changes 看，这一轮的核心不是继续改 shader，也不是继续改 layout，而是把“统一 DrivingInputHUD 渲染链”正式挂到 iOS 现有 overlay 装配路径上：

- 新增 `DrivingInputHUDMetalRenderer.swift`
- `iOSViewController.swift` 不再实例化 `SteeringIndicatorMetalRenderer`
- `combinedMetalOverlayRenderers` 与 `runtime.addFrameRenderer(...)` 都切到 `DrivingInputHUDMetalRenderer`

本轮刻意不做的是：

- 不修改 `macOSViewController.swift`
- 不修改 `DrivingInputHUDMetalPipeline.swift`
- 不修改 `DrivingInputHUD.metal`
- 不清理旧的 `SteeringIndicatorMetalRenderer.swift` 文件本体

## 1. `DrivingInputHUDMetalRenderer.swift`：新增正式的统一 HUD renderer

在修改前，这个文件还不存在；虽然阶段3已经有统一的 `DrivingInputHUDMetalPipeline`，但 iOS 运行时装配仍然只能通过旧的 `SteeringIndicatorMetalRenderer` 名字去接入。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift
// 函数/作用域: 新文件（修改前不存在）
// 修改前功能: 统一 DrivingInputHUD renderer 尚未创建；iOS overlay 组装还没有一个正式以 DrivingInputHUD 命名的 MetalComposableRenderer 承接统一 HUD pipeline。
// [文件不存在]
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift
// 函数/作用域: DrivingInputHUDMetalRenderer / renderFrame(_:) / encodePendingFrame(...)
// 修改后功能: 新增正式的 DrivingInputHUD renderer，把 runtime 发布的 drivingInputHUD 快照缓存为 pending frame，并交给统一的 DrivingInputHUDMetalPipeline 编码绘制。
@MainActor
final class DrivingInputHUDMetalRenderer: MetalComposableRenderer {
    private struct PendingDrivingInputHUDMetalFrame {
        var frameIndex: UInt64
        var drivingInputHUD: RenderDrivingInputHUDSnapshot
    }

    private let drivingInputHUDMetalPipeline: DrivingInputHUDMetalPipeline
    private var pendingFrame: PendingDrivingInputHUDMetalFrame?

    init?(device: MTLDevice) {
        guard let drivingInputHUDMetalPipeline = DrivingInputHUDMetalPipeline(device: device) else {
            return nil
        }

        self.drivingInputHUDMetalPipeline = drivingInputHUDMetalPipeline
    }

    func renderFrame(_ context: RuntimeFrameContext) {
        guard context.presentation?.isVisible == true,
              let drivingInputHUD = context.renderFrameSnapshot?.drivingInputHUD else {
            pendingFrame = nil
            return
        }

        pendingFrame = PendingDrivingInputHUDMetalFrame(
            frameIndex: context.frameIndex,
            drivingInputHUD: drivingInputHUD
        )
    }

    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    ) {
        guard let pendingFrame,
              pendingFrame.frameIndex == envelope.frameIndex else {
            return
        }

        drivingInputHUDMetalPipeline.encode(
            drivingInputHUD: pendingFrame.drivingInputHUD,
            presentation: envelope.presentation,
            viewportLayout: envelope.viewportLayout,
            colorPixelFormat: envelope.colorPixelFormat,
            depthStencilPixelFormat: envelope.depthStencilPixelFormat,
            into: encoder
        )
    }
}
```

这里真实完成的是“renderer 层的正式命名迁移”：

1. 统一 HUD 现在不再只是挂在旧 steering renderer 名字下面的过渡实现。
2. `DrivingInputHUDMetalRenderer` 直接承接阶段3已经落地的统一 pipeline，因此阶段4不需要重复改 GPU 逻辑。
3. pending frame 的缓存与匹配逻辑仍然保持和旧 renderer 一致，没有改变 overlay 提交时序。

## 2. `iOSViewController.swift`：把 iOS overlay 装配路径从 steeringIndicatorMetalRenderer 切到 drivingInputHUDMetalRenderer

在修改前，`iOSViewController` 里仍然使用旧的 `steeringIndicatorMetalRenderer` 名称和类型：

- 懒加载实例名是 `steeringIndicatorMetalRenderer`
- `combinedMetalOverlayRenderers` 里追加的是 `steeringIndicatorMetalRenderer`
- `runtime.addFrameRenderer(...)` 注册的也是 `steeringIndicatorMetalRenderer`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: steeringIndicatorMetalRenderer / combinedMetalOverlayRenderers / loadView()
// 修改前功能: iOS overlay 组装仍通过旧的 steeringIndicatorMetalRenderer 名称接入统一 HUD 绘制链，阶段4之前还没有完成 renderer 命名与注册点的正式替换。
private lazy var steeringIndicatorMetalRenderer: SteeringIndicatorMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }

    return SteeringIndicatorMetalRenderer(device: device)
}()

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

if let steeringIndicatorMetalRenderer {
    runtime.addFrameRenderer(steeringIndicatorMetalRenderer)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: drivingInputHUDMetalRenderer / combinedMetalOverlayRenderers / loadView()
// 修改后功能: iOS overlay 组装正式切到 DrivingInputHUDMetalRenderer，combined overlay 列表与 runtime renderer 注册点同步替换，并保持顺序 VirtualControls -> DrivingInputHUD -> RaceHUD。
private lazy var drivingInputHUDMetalRenderer: DrivingInputHUDMetalRenderer? = {
    guard let device = gameView.metalDevice else {
        return nil
    }

    return DrivingInputHUDMetalRenderer(device: device)
}()

private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
    var renderers: [any MetalComposableRenderer] = []
    if let virtualControlsMetalRenderer {
        renderers.append(virtualControlsMetalRenderer)
    }
    if let drivingInputHUDMetalRenderer {
        renderers.append(drivingInputHUDMetalRenderer)
    }
    if let raceHUDMetalRenderer {
        renderers.append(raceHUDMetalRenderer)
    }
    return renderers
}()

if let drivingInputHUDMetalRenderer {
    runtime.addFrameRenderer(drivingInputHUDMetalRenderer)
}
```

这里真实发生的变化是：

1. iOS 平台层的实例名、overlay renderer 列表和 runtime 注册点已经同步切到 `DrivingInputHUDMetalRenderer`。
2. overlay 顺序仍然保持 `VirtualControls -> DrivingInputHUD -> RaceHUD`，没有破坏现有覆盖层叠顺序。
3. 阶段4之后，旧的 `SteeringIndicatorMetalRenderer` 已经不再是 iOS 主装配路径上的活动节点。

## 阶段4完成后的系统状态

从当前实现看，阶段4已经正式达成计划目标：

1. `DrivingInputHUDMetalRenderer` 已经作为统一 HUD 的正式 renderer 落地。
2. `iOSViewController.swift` 已经不再把 steering-only renderer 作为活动装配点。
3. 统一 HUD 的活跃链路现在是：
   `RenderDrivingInputHUDSnapshot -> DrivingInputHUDLayoutResolver -> DrivingInputHUDMetalPipeline -> DrivingInputHUDMetalRenderer -> iOSViewController overlay assembly`

因此，阶段5开始时可以集中处理旧 `SteeringIndicator*` 命名残留与最终行为验证，而不用再回头改平台装配。

## 验证结果

```bash
# 文件路径: 阶段4验证结果（IDE 诊断）
# 函数/命令: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift", "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift"])
# 功能说明: 检查本轮新增 renderer 与 iOS 组装修改是否引入新的 linter / IDE diagnostics。
GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift -> 无新增问题
GameEngine_Ver_2/Platform/iOS/iOSViewController.swift -> 无新增问题
```

```bash
# 文件路径: 项目根目录（阶段4构建回归）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build && xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 回归确认新的 DrivingInputHUDMetalRenderer 已被工程纳入编译，iOS overlay 装配替换没有破坏 iOS / macOS 编译路径；同一次构建日志中出现了两次 “BUILD SUCCEEDED”。
Result: iOS Simulator Debug build succeeded
Result: macOS Debug build succeeded
```

## 当前工作区结论

- 生成本记录前，阶段4源码 worktree 包含 `1` 个已跟踪文件修改和 `1` 个未跟踪新文件。
- 本轮新增的记录文件是 `commit_records/20260421_155218_stage4_driving_input_hud_renderer_and_ios_assembly.md`。
- 生成本记录后，工作区会额外出现这个新的未跟踪 markdown 记录文件。
- 本轮没有提交代码。
