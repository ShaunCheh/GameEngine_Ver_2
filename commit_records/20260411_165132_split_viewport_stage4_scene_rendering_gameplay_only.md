# 20260411_165132_split_viewport_stage4_scene_rendering_gameplay_only

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 4：把场景渲染限制到 gameplay viewport”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成了 `MetalRenderer` 的场景 viewport 收口；没有进入阶段 5 的 iOS 装配层比例配置接入。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段4”直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
```

## 1. `MetalRenderer.swift` 不再按全部 viewport 循环编码场景

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 修改前会对 viewportLayout.viewports 全量循环编码三角形；一旦 splitVertical 产出两个 viewport，场景就会在上下两个区域各画一遍。
encoder.label = "MetalRenderer.MainPass.\(pendingFrame.frameIndex)"
for viewport in pendingFrame.viewportLayout.viewports {
    guard let clippedViewportRect = clippedViewportRect(
        rectPxTopLeft: viewport.rectPxTopLeft,
        drawablePixelSize: drawablePixelSize
    ), let metalViewport = metalViewport(
        for: clippedViewportRect
    ), let scissorRect = scissorRect(
        for: clippedViewportRect
    ) else {
        continue
    }

    encoder.setViewport(metalViewport)
    encoder.setScissorRect(scissorRect)

    if let triangle {
        trianglePipeline.encode(
            triangle: triangle,
            viewportRectPxTopLeft: clippedViewportRect,
            colorPixelFormat: renderTarget.colorPixelFormat,
            into: encoder
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 阶段4把场景绘制收口成单一 scene viewport 选择，优先 gameplay，回退 mainViewport，从根因上避免场景被重复画到下半区。
encoder.label = "MetalRenderer.MainPass.\(pendingFrame.frameIndex)"
if let triangle,
   let sceneViewport = sceneViewport(in: pendingFrame.viewportLayout),
   let clippedViewportRect = clippedViewportRect(
       rectPxTopLeft: sceneViewport.rectPxTopLeft,
       drawablePixelSize: drawablePixelSize
   ), let metalViewport = metalViewport(
       for: clippedViewportRect
   ), let scissorRect = scissorRect(
       for: clippedViewportRect
   ) {
    encoder.setViewport(metalViewport)
    encoder.setScissorRect(scissorRect)
    trianglePipeline.encode(
        triangle: triangle,
        viewportRectPxTopLeft: clippedViewportRect,
        colorPixelFormat: renderTarget.colorPixelFormat,
        into: encoder
    )
}
```

变更说明：

- 这次的根因修复点，是把“场景应该画到哪个 viewport”从隐式遍历改成显式选择。
- 在 `splitVertical` 策略下，场景现在只会编码到一个 viewport，不会再因为 `viewports` 数量变成 2 而被重复绘制。
- `clippedViewportRect`、`metalViewport`、`scissorRect` 这些现有裁剪逻辑继续复用，只是输入从“遍历当前 viewport”改成了“选中的 scene viewport”。

## 2. `MetalRenderer.swift` 新增明确的 scene viewport 选择逻辑

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 修改前没有独立的 scene viewport 选择逻辑，场景去哪画完全取决于 viewports 数组里有几个元素以及循环如何执行。
for viewport in pendingFrame.viewportLayout.viewports {
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: sceneViewport(in:)
// 功能说明: 阶段4新增统一的场景 viewport 选择函数，优先 `.gameplay`，回退 `mainViewport`，兼容 splitVertical 与 singleFullSurface 两条路径。
private func sceneViewport(in viewportLayout: ViewportLayout) -> ViewportDescriptor? {
    viewportLayout.viewport(for: .gameplay) ?? viewportLayout.mainViewport
}
```

变更说明：

- 在分屏模式下，`sceneViewport(in:)` 会优先拿到 `ViewportID.gameplay`。
- 在非分屏或旧路径下，如果没有 `.gameplay`，则继续回退到 `mainViewport`，不破坏 `singleFullSurface` 兼容性。
- 这样把 scene viewport 的选择逻辑从渲染循环里抽出来，后续如果再有新策略，也只需要在这里集中调整。

## 3. 本阶段刻意没有做的事

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 阶段4保留虚拟手柄 overlay 仍在同一个 host-owned render pass 中编码，没有引入第二个 Metal presenter。
virtualControlsMetalPipeline.encode(
    virtualControls: pendingFrame.virtualControls,
    presentation: pendingFrame.presentation,
    colorPixelFormat: renderTarget.colorPixelFormat,
    into: encoder
)
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数名: encode(virtualControls:presentation:colorPixelFormat:into:)
// 功能说明: 阶段4没有修改虚拟手柄 Metal overlay 的全屏 clip 数学，当前仍按既有全局逻辑坐标工作。
func encode(
    virtualControls: VirtualControlsState,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
)
```

说明：

- 也就是说，阶段4解决的是“场景只画到哪里”，不是“手柄 overlay 如何再细分裁剪”。
- 如果后续截图验证发现底部 overlay 仍有额外裁切需求，再另行追加 controls scissor 修正；这不属于本次记录范围。

## 结果总结

- `MetalRenderer` 现在已经不会再按全部 viewport 重复编码场景。
- 在 `splitVertical` 策略下，场景会优先绘制到 `gameplay` viewport，也就是上半区。
- `singleFullSurface` 仍然兼容，因为 scene viewport 选择逻辑保留了 `mainViewport` fallback。
- 虚拟手柄 overlay 仍在同一个 render pass 中编码，没有破坏方案二既有的单 presenter 约束。

## 验证结果

```bash
# 文件路径: 代码诊断
# 函数名: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift"])
# 功能说明: 阶段4修改后，直接变更文件未引入新的 IDE 诊断问题。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段4修改后，iOS 路径编译通过，说明 scene viewport 收口没有破坏移动端 Metal 渲染路径。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段4修改后，macOS 路径也编译通过，说明 `sceneViewport(in:)` 的 fallback 没有破坏桌面端路径。
# 结果: BUILD SUCCEEDED
```
