# 20260411_164352_split_viewport_stage2_layout_generation

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 2：在 `ViewportSystem` 中真正产出上下分屏布局”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成了分屏几何与高度约束的正式实现；没有进入阶段 3 的虚拟手柄 viewport 绑定，也没有进入阶段 4 的场景渲染裁剪。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift" "GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段2”直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
 M GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
```

## 1. `ViewportPolicy.swift` 补充最小 gameplay 高度约束

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
// 函数名: SplitVerticalViewportConfiguration
// 功能说明: 阶段1只有 gameplay 比例和 controls 最小高度约束，无法防止 gameplay 区在小高度设备上被进一步压扁。
import CoreGraphics
import Foundation

struct SplitVerticalViewportConfiguration: Equatable {
    var gameplayHeightRatio: CGFloat = 0.5
    var minimumControlsHeight: CGFloat = 220
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
// 函数名: SplitVerticalViewportConfiguration
// 功能说明: 阶段2新增 minimumGameplayHeight，让 splitVertical 在优先保底 controls 区之后，仍能给 gameplay 区保留最低可用高度。
import CoreGraphics
import Foundation

struct SplitVerticalViewportConfiguration: Equatable {
    var gameplayHeightRatio: CGFloat = 0.5
    var minimumControlsHeight: CGFloat = 220
    var minimumGameplayHeight: CGFloat = 160
}
```

变更说明：

- `minimumControlsHeight` 只能保证底部 controls 区不低于最小值，但并不能阻止 gameplay 区被进一步压缩。
- 阶段2把 `minimumGameplayHeight` 一并纳入配置，是为了让上下分屏在小高度设备、极端比例或较大 safe area 下仍保持基本可用性。

## 2. `ViewportSystem.swift` 从“占位回退”切到“真实产出两个 viewport”

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: compute(presentation:policy:)
// 功能说明: 阶段1里 splitVertical 只是合法策略输入，但运行时仍直接回退到 singleFullSurface 的全屏单 viewport。
enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            return singleFullSurfaceLayout(from: presentation)
        case .splitVertical:
            return singleFullSurfaceLayout(from: presentation)
        }
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: compute(presentation:policy:) / splitVerticalLayout(from:configuration:)
// 功能说明: 阶段2开始为 splitVertical 真正计算 gameplay 与 virtualControls 两个 viewport，并结合 safe area、比例和最小高度约束做 clamp。
enum ViewportSystem {
    static func compute(
        presentation: PresentationState,
        policy: ViewportPolicy
    ) -> ViewportLayout {
        switch policy {
        case .singleFullSurface:
            return singleFullSurfaceLayout(from: presentation)
        case .splitVertical(let configuration):
            return splitVerticalLayout(from: presentation, configuration: configuration)
        }
    }

    private static func splitVerticalLayout(
        from presentation: PresentationState,
        configuration: SplitVerticalViewportConfiguration
    ) -> ViewportLayout {
        let drawableSize = normalizedDrawableSize(from: presentation)
        let drawableWidth = drawableSize.width.rounded(.down)
        let drawableHeight = drawableSize.height.rounded(.down)

        let safeTop = safeInsetTopPx(from: presentation, drawableHeight: drawableHeight)
        let safeBottom = safeInsetBottomPx(
            from: presentation,
            drawableHeight: drawableHeight,
            safeTop: safeTop
        )
        let safeContentHeight = max(drawableHeight - safeTop - safeBottom, 0)

        let clampedRatio = clamp(configuration.gameplayHeightRatio, min: 0, max: 1)
        let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
            from: presentation,
            drawableHeight: drawableHeight
        )
        let minimumControlsHeight = minimumPixelHeight(
            logicalHeight: configuration.minimumControlsHeight,
            pixelsPerLogicalPointY: pixelsPerLogicalPointY,
            maxHeight: safeContentHeight
        )
        let maximumGameplayHeight = max(safeContentHeight - minimumControlsHeight, 0)
        let minimumGameplayHeight = minimumPixelHeight(
            logicalHeight: configuration.minimumGameplayHeight,
            pixelsPerLogicalPointY: pixelsPerLogicalPointY,
            maxHeight: maximumGameplayHeight
        )

        let desiredGameplayHeight = clamp(
            (safeContentHeight * clampedRatio).rounded(.toNearestOrAwayFromZero),
            min: 0,
            max: maximumGameplayHeight
        )
        let gameplaySafeHeight = max(desiredGameplayHeight, minimumGameplayHeight)
        let gameplayViewportHeight = safeTop + gameplaySafeHeight
        let controlsViewportOriginY = gameplayViewportHeight
        let controlsViewportHeight = max(drawableHeight - controlsViewportOriginY, 0)

        return ViewportLayout(
            presentationPixelSize: drawableSize,
            viewports: [
                ViewportDescriptor(
                    id: .gameplay,
                    rectPxTopLeft: CGRect(
                        x: 0,
                        y: 0,
                        width: drawableWidth,
                        height: gameplayViewportHeight
                    )
                ),
                ViewportDescriptor(
                    id: .virtualControls,
                    rectPxTopLeft: CGRect(
                        x: 0,
                        y: controlsViewportOriginY,
                        width: drawableWidth,
                        height: controlsViewportHeight
                    )
                )
            ]
        )
    }
}
```

变更说明：

- `.splitVertical(...)` 现在不再回退到全屏单 viewport，而是正式产出两个像素矩形。
- `viewports` 顺序固定为 `gameplay` 在前、`virtualControls` 在后，这样现有 `mainViewport` fallback 仍自然偏向游戏区。
- viewport 宽度保持整块 drawable 的全宽，切分只发生在纵向高度上，这样后续场景渲染仍可吃满宽度。

## 3. `ViewportSystem.swift` 新增 safe area 与像素高度换算辅助函数

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: normalizedDrawableSize(from:)
// 功能说明: 修改前 ViewportSystem 只需要知道 drawable 的整体宽高，不需要处理 safe area 与逻辑点到像素的高度换算。
private static func normalizedDrawableSize(from presentation: PresentationState) -> CGSize {
    let drawableSize = presentation.resolvedDrawablePixelSize
    return CGSize(
        width: max(drawableSize.width, 0),
        height: max(drawableSize.height, 0)
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift
// 函数名: drawablePixelsPerLogicalPointY(from:drawableHeight:) / safeInsetTopPx(from:drawableHeight:) / safeInsetBottomPx(from:drawableHeight:safeTop:) / minimumPixelHeight(logicalHeight:pixelsPerLogicalPointY:maxHeight:) / clamp(_:min:max:)
// 功能说明: 阶段2新增一组辅助函数，把 PresentationState 中的 safeAreaInsets 和逻辑高度约束换算到 drawable 像素空间，再用于分屏几何计算。
private static func drawablePixelsPerLogicalPointY(
    from presentation: PresentationState,
    drawableHeight: CGFloat
) -> CGFloat {
    guard drawableHeight > 0, presentation.logicalSize.height > 0 else {
        return 0
    }

    return drawableHeight / presentation.logicalSize.height
}

private static func safeInsetTopPx(
    from presentation: PresentationState,
    drawableHeight: CGFloat
) -> CGFloat {
    let rawInset = max(presentation.safeAreaInsets.top, 0)
    let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
        from: presentation,
        drawableHeight: drawableHeight
    )
    return min((rawInset * pixelsPerLogicalPointY).rounded(.up), drawableHeight)
}

private static func safeInsetBottomPx(
    from presentation: PresentationState,
    drawableHeight: CGFloat,
    safeTop: CGFloat
) -> CGFloat {
    let rawInset = max(presentation.safeAreaInsets.bottom, 0)
    let pixelsPerLogicalPointY = drawablePixelsPerLogicalPointY(
        from: presentation,
        drawableHeight: drawableHeight
    )
    let remainingHeight = max(drawableHeight - safeTop, 0)
    return min((rawInset * pixelsPerLogicalPointY).rounded(.up), remainingHeight)
}

private static func minimumPixelHeight(
    logicalHeight: CGFloat,
    pixelsPerLogicalPointY: CGFloat,
    maxHeight: CGFloat
) -> CGFloat {
    guard logicalHeight > 0, pixelsPerLogicalPointY > 0, maxHeight > 0 else {
        return 0
    }

    return min((logicalHeight * pixelsPerLogicalPointY).rounded(.up), maxHeight)
}

private static func clamp(_ value: CGFloat, min minValue: CGFloat, max maxValue: CGFloat) -> CGFloat {
    Swift.max(minValue, Swift.min(value, maxValue))
}
```

变更说明：

- `PresentationState.safeAreaInsets` 在当前工程里是逻辑坐标，因此阶段2先把它换算成 drawable 像素，再参与 viewport 切分。
- `minimumControlsHeight` 和 `minimumGameplayHeight` 也是逻辑高度约束，因此同样先转换到像素空间，再和 `safeContentHeight` 组合计算。
- 这样可以保证 viewport 计算与 `ViewportDescriptor.rectPxTopLeft` 的像素语义保持一致。

## 4. 本阶段刻意没有做的事

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数名: make(presentation:viewportLayout:viewportID:handedness:)
// 功能说明: 阶段2还没有改 VirtualControlsSystem 的调用方，因此虚拟手柄当前还没有显式切到 `.virtualControls` viewport。
static func make(
    presentation: PresentationState,
    viewportLayout: ViewportLayout,
    viewportID: ViewportID = .main,
    handedness: VirtualControlsHandedness = .leftMovementRightActions
) -> VirtualControlsLayout?
```

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift
// 函数名: drawPendingFrame(to:)
// 功能说明: 阶段2还没有收口场景绘制范围，当前 MetalRenderer 仍会按 viewportLayout.viewports 全量循环编码场景。
for viewport in pendingFrame.viewportLayout.viewports {
    // ...
}
```

说明：

- 也就是说，阶段2解决的是“viewport 数据到底怎么产出”，还没有解决“谁消费哪个 viewport”。
- 真正让上半区只画游戏、下半区只放手柄，分别会在阶段3和阶段4完成。

## 结果总结

- `SplitVerticalViewportConfiguration` 现在已经具备 `minimumGameplayHeight`，分屏约束更完整。
- `ViewportSystem` 现在已经能基于 `safeAreaInsets`、`resolvedDrawablePixelSize`、比例和最小高度，稳定产出 `gameplay` / `virtualControls` 两个 viewport。
- viewport 顺序已经固定为 `gameplay` 在前、`virtualControls` 在后，为后续兼容 fallback 做好了铺垫。
- 本阶段之后，runtime 终于有了真实的上下分屏几何，但手柄输入路由和场景绘制裁剪仍留在后续阶段。

## 验证结果

```bash
# 文件路径: 代码诊断
# 函数名: ReadLints(paths: ["GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift", "GameEngine_Ver_2/Runtime/Display/ViewportSystem.swift"])
# 功能说明: 阶段2修改后，两个直接变更文件未引入新的 IDE 诊断问题。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段2修改后，iOS 路径编译通过，说明 splitVertical 的真实 viewport 产出逻辑没有破坏现有移动端构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段2修改后，macOS 路径也编译通过，说明新增的高度约束和 viewport 计算辅助函数没有引入桌面端回归。
# 结果: BUILD SUCCEEDED
```
