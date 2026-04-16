# 20260416_222437_stage5_scheme3_remove_legacy_metal_renderer

## 记录范围

- 本文件如实记录 `@.cursor/plans/方案三改造计划_21b0bf06.plan.md` 的“阶段 5：删除旧组合实现与清理遗留 API”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `date`、`git status --short -- ...`、`git diff -- ...`、当前源码，以及本轮已经完成的构建与诊断验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段实际代码差异只涉及 4 个文件：`CombinedMetalFrameDrawer.swift`、`MetalRenderer.swift`、`TrianglePipeline.swift`、`VirtualControlsMetalPipeline.swift`。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数/命令: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift"
# 功能说明: 下面是生成本记录前，与阶段 5 直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
 D GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
```

## 1. `CombinedMetalFrameDrawer.swift` 收紧失效链

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: renderFrame(_:) / invalidatePendingFrame()
// 修改前功能: drawer 只缓存并清理自己的公共 envelope；子 renderer 的 pending frame 没有在这里被同步失效。
/// Caches the shared presentation envelope and asks the host view to
/// schedule a draw. Scene data stays cached in SceneMetalRenderer.
func renderFrame(_ context: RuntimeFrameContext) {
    // ... 省略无关代码 ...
}

func invalidatePendingFrame() {
    pendingFrame = nil
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift
// 函数/作用域: renderFrame(_:) / invalidatePendingFrame()
// 修改后功能: drawer 不只清自己的 envelope，还会同步清掉 scene renderer 和全部 overlay renderers 的 pending frame，避免 pause / stop / focusLost 后残留旧缓存。
/// Caches the shared presentation envelope and asks the host view to
/// schedule a draw. Scene and overlay content remain cached inside the
/// composable renderers that this drawer coordinates.
func renderFrame(_ context: RuntimeFrameContext) {
    // ... 省略无关代码 ...
}

func invalidatePendingFrame() {
    pendingFrame = nil
    sceneRenderer.invalidatePendingFrame()
    for overlayRenderer in overlayRenderers {
        overlayRenderer.invalidatePendingFrame()
    }
}
```

变更说明：

- 这一步把阶段 5 计划里要求复核的 `invalidatePendingFrame()` 失效链，直接落到了组合层实现上。
- `CombinedMetalFrameDrawer` 现在可以作为“总失效入口”主动清理自己协调的子 renderer，而不是只清自己的 envelope。
- 注释也同步改成最终语义，不再把 `SceneMetalRenderer` 单独写成唯一缓存方。

## 2. 删除旧 `MetalRenderer.swift` 与遗留开关 API

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数/作用域: 类型定义 / invalidatePendingFrame() / setVirtualControlsOverlayEnabled(_:) / drawPendingFrame(to:)
// 修改前功能: 旧方案二仍保留一个把 scene、virtual controls、command buffer、present 绑在一起的单体 presenter，并暴露旧 overlay 开关 API。
final class MetalRenderer: RuntimeFrameRenderer, RuntimeFrameRendererLifecycleAware, MetalFrameDrawing {
    private let trianglePipeline: TrianglePipeline
    private let virtualControlsMetalRenderer: VirtualControlsMetalRenderer
    private var pendingFrame: PendingMetalFrame?
    private var isVirtualControlsOverlayEnabled = false

    func invalidatePendingFrame() {
        pendingFrame = nil
        virtualControlsMetalRenderer.invalidatePendingFrame()
    }

    func setVirtualControlsOverlayEnabled(_ isEnabled: Bool) {
        isVirtualControlsOverlayEnabled = isEnabled
        if !isEnabled {
            virtualControlsMetalRenderer.invalidatePendingFrame()
        }
    }

    func drawPendingFrame(to renderTarget: MetalRenderTarget) {
        // ... 省略场景编码与 clearColor 逻辑 ...
        if isVirtualControlsOverlayEnabled {
            virtualControlsMetalRenderer.encodePendingFrame(
                matching: envelope,
                into: encoder
            )
        }
        commandBuffer.present(renderTarget.drawable)
        commandBuffer.commit()
    }
}
```

修改后：

```bash
# 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/
# 函数/命令: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift"
# 修改后功能: 旧单体 presenter 文件已经从当前源码里删除。
 D GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
```

```bash
# 文件路径: GameEngine_Ver_2
# 函数/命令: 代码检索（rg）
# 修改后功能: 确认阶段 5 完成后，源码中不再保留旧 `MetalRenderer` 类型定义和 `setVirtualControlsOverlayEnabled(_:)` 这类只服务旧组合路径的 API。
# 检索模式: \bMetalRenderer\b | setVirtualControlsOverlayEnabled\(
# 结果: No matches found
```

变更说明：

- 阶段 4 之后，平台装配已经全部切到 `SceneMetalRenderer + VirtualControlsMetalRenderer + CombinedMetalFrameDrawer`，因此阶段 5 直接删除旧 `MetalRenderer.swift`，不再保留双轨运行时。
- 随着旧文件一起消失的，还包括 `setVirtualControlsOverlayEnabled(_:)` 这种只给旧 presenter 内部开关服务的遗留 API。
- 当前真实代码路径只剩方案三一套组合链，避免后续演进时再被旧 presenter 语义反向牵制。

## 3. `TrianglePipeline.swift` 注释收敛为最终职责

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: 类型定义注释
// 修改前功能: 注释还停留在“阶段 0 占位说明”，语义仍然依赖方案三改造过程。
@MainActor
// Stage 0 fixes this file as the scene GPU helper ownership point. Renderer
// composition changes happen above this layer in later scheme-3 stages.
final class TrianglePipeline {
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: 类型定义注释
// 修改后功能: 注释改成最终职责描述，明确它只是 scene primitives 的纯 GPU helper。
@MainActor
// Pure GPU helper for scene primitives. Higher-level renderer composition stays
// outside this type so the same pipeline can be reused by different drawers.
final class TrianglePipeline {
```

变更说明：

- 这里没有改任何 Metal 编码逻辑，改的是类型语义说明。
- 阶段 5 的目标之一，是把“阶段性说明”清掉，避免仓库里继续保留“后续阶段再处理”的过渡注释。

## 4. `VirtualControlsMetalPipeline.swift` 注释收敛为最终职责

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: 类型定义注释
// 修改前功能: 注释还在描述“后续会抽出 dedicated renderer”的中间态。
@MainActor
// Stage 0 fixes this file as the virtual-controls GPU helper ownership point.
// Renderer composition stays above this layer until the dedicated renderer is
// extracted in later stages.
final class VirtualControlsMetalPipeline {
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: 类型定义注释
// 修改后功能: 注释改成最终职责描述，明确 enablement 和 composition 已经留在 renderer 层，这里只负责 Metal encode 细节。
@MainActor
// Pure GPU helper for virtual-controls primitives. Enablement and composition
// stay in the renderer layer so this type only owns Metal encode details.
final class VirtualControlsMetalPipeline {
```

变更说明：

- 这一步和 `TrianglePipeline.swift` 一样，目的是把过渡阶段注释收束成最终边界说明。
- 现在仓库里的文字语义已经和当前代码结构一致：`VirtualControlsMetalPipeline` 只管 GPU encode，不再承载“开关逻辑还没迁走”的暗示。

## 结果总结

- 旧 `MetalRenderer.swift` 已经从当前源码中删除，方案二的单体 presenter 不再保留。
- `CombinedMetalFrameDrawer` 已经补齐对子 renderer 的统一失效能力，生命周期失效链在组合层上更完整。
- `TrianglePipeline.swift` 和 `VirtualControlsMetalPipeline.swift` 的注释都已经收束为方案三落地后的最终职责说明。
- 本轮阶段 5 的真实代码差异只剩“删旧实现 + 收紧失效链 + 清理过渡语义”，没有引入新的平台装配改动。

## 验证结果

```bash
# 文件路径: 诊断检查
# 函数/命令: ReadLints
# 功能说明: 检查本轮涉及的 Metal 渲染文件是否引入新的 IDE 诊断错误。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证（iOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 验证删除 `MetalRenderer.swift` 后，iOS 目标能够清理旧编译产物并继续通过编译。
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug-iphoneos/GameEngine_Ver_2.build/Objects-normal/arm64/MetalRenderer.o'
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug-iphoneos/GameEngine_Ver_2.build/Objects-normal/arm64/MetalRenderer.stringsdata'
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug-iphoneos/GameEngine_Ver_2.build/Objects-normal/arm64/MetalRenderer.swiftconstvalues'
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 工程构建验证（macOS）
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 验证删除 `MetalRenderer.swift` 后，macOS 目标也能清理旧编译产物并继续通过编译。
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug/GameEngine_Ver_2.build/Objects-normal/arm64/MetalRenderer.o'
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug/GameEngine_Ver_2.build/Objects-normal/x86_64/MetalRenderer.o'
note: Removed stale file '/Users/shaun/Library/Developer/Xcode/DerivedData/GameEngine_Ver_2-ekbsyayettgbzrdqhlktmqtffgar/Build/Intermediates.noindex/GameEngine_Ver_2.build/Debug/GameEngine_Ver_2.build/Objects-normal/arm64/MetalRenderer.swiftconstvalues'
** BUILD SUCCEEDED **
```
