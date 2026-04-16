# 20260416_185516_stage1_scheme3_metal_composition_contracts

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 1：抽取组合契约与共享帧封套”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short`、`git diff -- ...`、当前源码，以及本轮构建与诊断验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成“方案三组合合同与公共帧封套”落地，没有进入阶段 2 的场景链拆分，也没有改变当前 `MetalRenderer` 的真实运行路径。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short
# 功能说明: 下面是生成本记录前，与本轮阶段 1 直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
?? GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
```

## 1. 新增 `MetalCompositionContracts.swift`，正式落地方案三组合合同

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: 不适用（新文件）
// 修改前功能: 文件不存在；方案三还没有正式的“公共帧封套 + 子 renderer 组合协议”定义。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift
// 函数/作用域: CombinedMetalFrameEnvelope / MetalComposableRenderer
// 修改后功能: 为方案三新增公共帧封套和子 renderer 组合协议，明确后续独立 renderer 只负责缓存和 encode，不直接拿 drawable 或 present。
import CoreGraphics
import Metal

/// Carries only the shared frame metadata that a higher-level combined drawer
/// can pass down after the host has created the real render target.
struct CombinedMetalFrameEnvelope {
    var frameIndex: UInt64
    var presentation: PresentationState
    var viewportLayout: ViewportLayout
    var drawablePixelSize: CGSize
    var colorPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalComposableRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware {
    /// Encodes the renderer's pending frame into an encoder owned by a combined
    /// drawer. Implementations must not fetch drawables, create their own
    /// command buffers, or call present.
    func encodePendingFrame(
        matching envelope: CombinedMetalFrameEnvelope,
        into encoder: MTLRenderCommandEncoder
    )

    /// Returns a clear color only when this renderer owns scene clear
    /// semantics for the specified pending frame. Overlay renderers should use
    /// the default nil implementation.
    func clearColor(matching frameIndex: UInt64) -> RenderClearColor?
}

extension MetalComposableRenderer {
    func clearColor(matching frameIndex: UInt64) -> RenderClearColor? {
        nil
    }
}
```

变更说明：

- `CombinedMetalFrameEnvelope` 只承载组合层真正需要的共享数据：`frameIndex`、`presentation`、`viewportLayout`、`drawablePixelSize`、`colorPixelFormat`。
- `MetalComposableRenderer` 明确了后续子 renderer 的职责边界：它们仍然是 `RuntimeFrameRenderer` 和 `RuntimeFrameRendererLifecycleAware`，但额外暴露 encode 能力给未来的组合层使用。
- `clearColor(matching:)` 的默认实现返回 `nil`，意味着 overlay renderer 默认不拥有清屏语义；后续场景 renderer 再按需覆盖即可。
- 这一阶段没有改 [GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift) 的 `MetalFrameDrawing`，host 契约保持不变。

## 2. `CombinedMetalFrameDrawer.swift` 的注释升级为“未来组合多个 `MetalComposableRenderer`”

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 类型别名定义
// 修改前功能: 只声明这是阶段 0 的 host-facing 名称占位，还没有显式提到新的组合协议。
// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Later stages replace this alias with
// a real combined drawer that orchestrates multiple Metal renderers.
typealias CombinedMetalFrameDrawer = MetalRenderer
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: 类型别名定义
// 修改后功能: 注释明确后续真实 drawer 的职责目标是组合多个 MetalComposableRenderer，而不是笼统地“组合多个 renderer”。
// Stage 0 fixes the final host-facing type name without splitting the
// existing combined implementation yet. Stage 1 now fixes the composition
// contracts around that future split. Later stages replace this alias with a
// real combined drawer that orchestrates multiple MetalComposableRenderer
// instances.
typealias CombinedMetalFrameDrawer = MetalRenderer
```

变更说明：

- 这里没有改变 `typealias` 关系，`CombinedMetalFrameDrawer` 仍然等价于当前的 `MetalRenderer`。
- 真正变化的是语义锚点：阶段 1 之后，这个名字已经明确绑定到“未来组合多个 `MetalComposableRenderer`”这条设计线上。

## 3. `SceneMetalRenderer.swift` 注释明确将来通过新合同接入

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer 类型定义
// 修改前功能: 只说明阶段 0 固定了最终文件归属，尚未把它和任何组合合同联系起来。
import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again.
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: SceneMetalRenderer 类型定义
// 修改后功能: 注释明确后续场景 renderer 会在保持当前文件边界不变的前提下接入 MetalComposableRenderer 合同。
import Foundation

@MainActor
final class SceneMetalRenderer {
    // Stage 0 reserves the final scene renderer ownership point so later
    // stages can move scene frame caching and TrianglePipeline encoding here
    // without renaming files or platform assembly again. Stage 1 keeps the new
    // MetalComposableRenderer contract separate so this type can adopt it in
    // the real split without changing its final file boundary.
}
```

变更说明：

- 当前 `SceneMetalRenderer` 仍然是空骨架，没有开始缓存 `renderFrameSnapshot`，也没有实现 `encodePendingFrame(...)`。
- 阶段 1 的作用是把“它将来要接的协议是什么”先钉死，避免阶段 2 再回头改命名或边界。

## 4. `VirtualControlsMetalRenderer.swift` 注释明确将来通过新合同接入

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer 类型定义
// 修改前功能: 只说明阶段 0 固定了最终文件归属，尚未把它和任何组合合同联系起来。
import Foundation

@MainActor
final class VirtualControlsMetalRenderer {
    // Stage 0 reserves the final virtual-controls renderer ownership point so
    // later stages can move virtualControls caching and Metal overlay encoding
    // here without renaming files or platform assembly again.
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift
// 函数/作用域: VirtualControlsMetalRenderer 类型定义
// 修改后功能: 注释明确后续手柄 renderer 会在保持当前文件边界不变的前提下接入 MetalComposableRenderer 合同。
import Foundation

@MainActor
final class VirtualControlsMetalRenderer {
    // Stage 0 reserves the final virtual-controls renderer ownership point so
    // later stages can move virtualControls caching and Metal overlay encoding
    // here without renaming files or platform assembly again. Stage 1 keeps
    // the MetalComposableRenderer contract separate so this type can adopt it
    // during the real split without changing its final file boundary.
}
```

变更说明：

- 当前 `VirtualControlsMetalRenderer` 仍然没有实现 `RuntimeFrameRenderer` 或 `encodePendingFrame(...)`。
- 它现在和 `SceneMetalRenderer` 一样，先通过注释把后续要接入的合同与职责方向固定下来。

## 5. 本轮没有改动但被阶段 1 明确锁定的内容

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalHostContracts.swift
// 函数/作用域: MetalFrameDrawing 协议定义
// 说明: 本轮没有修改 host view 对外使用的 MetalFrameDrawing 契约。
// 说明: 这意味着 iOSGameView / macOSGameView 的 draw(in:) 入口没有变化。

// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: MetalRenderer 类型定义
// 说明: 本轮没有修改 renderFrame(_:)、drawPendingFrame(to:)、PendingMetalFrame 或 present 路径。
// 说明: 当前真实运行时行为仍然是旧 MetalRenderer 负责缓存、编码和提交。
```

说明：

- 这条记录很重要，因为它说明阶段 1 还没有进入“真正拆 renderer”的实现期。
- 当前新增的只是方案三的合同层，外部行为与阶段 0 完全一致。

## 结果总结

- `Runtime/Rendering/Metal` 下已经新增了方案三专用的组合合同文件 `MetalCompositionContracts.swift`。
- 仓库里现在有了两个关键新概念：
  - `CombinedMetalFrameEnvelope`
  - `MetalComposableRenderer`
- `CombinedMetalFrameDrawer`、`SceneMetalRenderer`、`VirtualControlsMetalRenderer` 三个阶段 0 占位文件，已经被阶段 1 的注释显式和新合同对齐。
- 当前 `MetalRenderer`、`MetalFrameDrawing`、平台 host view 的真实运行路径没有变化。

## 验证结果

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 1 改动后验证 iOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段 1 改动后验证 macOS 工程是否仍能通过编译。
# 结果: 命令 exit code 0（构建通过）
```

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮新增文件和修改文件是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```
