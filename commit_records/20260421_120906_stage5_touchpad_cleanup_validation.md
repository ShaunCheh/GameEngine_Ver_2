# 20260421_120906_stage5_touchpad_cleanup_validation

## 记录范围

- 本文件如实记录刚刚完成的“触控板策略化改造”阶段五源码修改，以及对应的验证结果。
- 文件名前缀时间戳 `20260421_120906` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 阶段五开始前，工作区为空；因此下面记录的 `git diff`、`git status` 与当前源码 changes，可以直接视为本轮阶段五本身的源码增量。
- 记录内容参考了本轮阶段五开始前的 `git status --short`、当前 `git status --short`、本轮相关路径的 `git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints`、`xcodebuild`、`simctl launch` 与截图产物，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `3` 个文件：
  - 已跟踪修改：`GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift`
  - 已跟踪修改：`GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift`
- 在生成本记录前，本轮没有修改任何既有 `.md` 文件，也没有提交代码；本记录文件本身由当前指令新增到 `commit_records`。

## 当前改动概览

```bash
# 文件路径: 项目根目录（阶段五实施前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 确认阶段五开工前工作树为空，因此当前源码 changes 可以直接视为本轮阶段五的真实增量。
# [无输出]
```

```bash
# 文件路径: 项目根目录（记录文件时间戳）
# 函数/命令: date +"%Y%m%d_%H%M%S"
# 功能说明: 获取本记录文件名与标题使用的实际时间戳。
20260421_120906
```

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 记录本轮“touchpad 清理与验证”修改在生成 markdown 记录前的真实工作树状态。
 M GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift
```

```bash
# 文件路径: 项目根目录（本轮源码差异统计）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift" "GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift"
# 功能说明: 统计本轮阶段五源码改动规模。
 .../iOS/UIViewVirtualControlsOverlayView.swift     | 51 +++++++------------
 .../Metal/VirtualControlsMetalPipeline.swift       | 55 ++++++++++----------
 .../Rendering/VirtualControlsPresentation.swift    | 58 ++++++++++++++++++++++
 3 files changed, 103 insertions(+), 61 deletions(-)
```

从当前 changes 看，阶段五的代码层工作不是再加新功能，而是把阶段四的过渡实现收口成共享合同：

1. 把 `touchpad` 的圆角、描边、活动点半径、inset、透明度规则收口到 `TouchpadVirtualControlsPresentation`。
2. 让 `Metal` 和 `UIView` 两条渲染链都消费 presentation 提供的共享指标，不再各自维护一套近似公式。
3. 在不引入新功能分支的前提下完成构建回归与 4 组 iOS 启动截图验证。

## 1. `VirtualControlsPresentation.swift`：把 touchpad 视觉规则提升为共享合同

阶段四结束时，`TouchpadVirtualControlsPresentation` 只承载 `padFrame`、`anchorPoint`、`currentPoint` 和轴值；真正的圆角、半径、描边宽度、透明度都还散落在 renderer 里。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift
// 函数/作用域: TouchpadVirtualControlsPresentation
// 功能说明: 阶段四时 presentation 只承载基础状态，具体的 cornerRadius / indicatorRadius / opacity 仍在 renderer 内部重复推导。
struct TouchpadVirtualControlsPresentation: Equatable {
    var padFrame: CGRect
    var anchorPoint: CGPoint? = nil
    var currentPoint: CGPoint? = nil
    var steeringValue: CGFloat = 0
    var throttleValue: CGFloat = 0

    var isVisible: Bool {
        padFrame.width > 0 && padFrame.height > 0
    }

    var isActive: Bool {
        anchorPoint != nil && currentPoint != nil
    }

    var activityMagnitude: CGFloat {
        max(abs(steeringValue), throttleValue)
    }

    func clampedAnchorPoint(inset margin: CGFloat) -> CGPoint? {
        guard let anchorPoint else {
            return nil
        }
        return anchorPoint.clamped(to: indicatorBounds(inset: margin))
    }

    func clampedCurrentPoint(inset margin: CGFloat) -> CGPoint? {
        guard let currentPoint else {
            return nil
        }
        return currentPoint.clamped(to: indicatorBounds(inset: margin))
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift
// 函数/作用域: TouchpadVirtualControlsPresentation
// 功能说明: 把 touchpad 的共享视觉指标集中到 presentation，供 Metal / UIView 两条渲染链复用，避免后续手感和视觉参数分叉。
struct TouchpadVirtualControlsPresentation: Equatable {
    var padFrame: CGRect
    var anchorPoint: CGPoint? = nil
    var currentPoint: CGPoint? = nil
    var steeringValue: CGFloat = 0
    var throttleValue: CGFloat = 0

    var activityMagnitude: CGFloat {
        max(abs(steeringValue), throttleValue)
    }

    var padCornerRadius: CGFloat {
        let minDimension = min(padFrame.width, padFrame.height)
        return min(max(minDimension * 0.08, 18), 32)
    }

    var padStrokeWidth: CGFloat {
        2
    }

    var indicatorRadius: CGFloat {
        let minDimension = min(padFrame.width, padFrame.height)
        return min(max(minDimension * 0.07, 18), 26)
    }

    var anchorIndicatorRadius: CGFloat {
        max(indicatorRadius * 0.72, 12)
    }

    var indicatorInset: CGFloat {
        indicatorRadius + 6
    }

    var padFillOpacity: CGFloat {
        isActive ? 0.10 + activityMagnitude * 0.08 : 0.10
    }

    var padStrokeOpacity: CGFloat {
        isActive ? 0.48 + activityMagnitude * 0.24 : 0.42
    }

    var indicatorFillOpacity: CGFloat {
        0.22 + activityMagnitude * 0.20
    }

    var indicatorStrokeOpacity: CGFloat {
        0.72 + activityMagnitude * 0.18
    }

    var clampedAnchorIndicatorCenter: CGPoint? {
        clampedAnchorPoint(inset: indicatorInset)
    }

    var clampedCurrentIndicatorCenter: CGPoint? {
        clampedCurrentPoint(inset: indicatorInset)
    }
}
```

这一步的根因修复点是：不再让两个 renderer 各自“猜”同一套 touchpad 视觉规则，而是让 presentation 成为单一事实来源。

## 2. `VirtualControlsMetalPipeline.swift`：改为完全消费共享 presentation 指标

阶段四时，Metal 渲染链虽然已经能画 `touchpad`，但仍内联了大量和 `UIView` 同构的数值逻辑。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: touchpadPadPrimitive(...) / touchpadAnchorPrimitive(...) / touchpadIndicatorPrimitive(...) / touchpadIndicatorRadius(...)
// 功能说明: 阶段四时 Metal 仍自行推导 activity、cornerRadius、indicatorRadius 与 inset，和 UIView 路径存在重复逻辑。
private func touchpadPadPrimitive(
    for touchpadPresentation: TouchpadVirtualControlsPresentation
) -> VirtualControlRoundedRectPrimitive {
    let activity = Float(touchpadPresentation.activityMagnitude)
    let fillColor = touchpadPresentation.isActive
        ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.10 + activity * 0.08)
        : rgba(0.22, 0.22, 0.24, 0.10)
    let strokeColor = touchpadPresentation.isActive
        ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, 0.48 + activity * 0.24)
        : rgba(0.30, 0.30, 0.33, 0.42)
    let minDimension = min(touchpadPresentation.padFrame.width, touchpadPresentation.padFrame.height)
    let cornerRadius = min(max(minDimension * 0.08, 18), 32)

    return VirtualControlRoundedRectPrimitive(
        frame: touchpadPresentation.padFrame,
        cornerRadius: cornerRadius,
        fillColor: fillColor,
        strokeColor: strokeColor,
        strokeWidth: 2
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: touchpadPadPrimitive(...) / touchpadAnchorPrimitive(...) / touchpadIndicatorPrimitive(...)
// 功能说明: Metal pipeline 不再自己持有 touchpad 视觉公式，而是直接消费 TouchpadVirtualControlsPresentation 提供的共享指标。
private func touchpadPadPrimitive(
    for touchpadPresentation: TouchpadVirtualControlsPresentation
) -> VirtualControlRoundedRectPrimitive {
    let fillColor = touchpadPresentation.isActive
        ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, Float(touchpadPresentation.padFillOpacity))
        : rgba(0.22, 0.22, 0.24, Float(touchpadPresentation.padFillOpacity))
    let strokeColor = touchpadPresentation.isActive
        ? rgba(50.0 / 255.0, 173.0 / 255.0, 230.0 / 255.0, Float(touchpadPresentation.padStrokeOpacity))
        : rgba(0.30, 0.30, 0.33, Float(touchpadPresentation.padStrokeOpacity))

    return VirtualControlRoundedRectPrimitive(
        frame: touchpadPresentation.padFrame,
        cornerRadius: touchpadPresentation.padCornerRadius,
        fillColor: fillColor,
        strokeColor: strokeColor,
        strokeWidth: touchpadPresentation.padStrokeWidth
    )
}

private func touchpadAnchorPrimitive(
    for touchpadPresentation: TouchpadVirtualControlsPresentation
) -> VirtualControlCirclePrimitive? {
    guard touchpadPresentation.isActive,
          let anchorPoint = touchpadPresentation.clampedAnchorIndicatorCenter else {
        return nil
    }

    return VirtualControlCirclePrimitive(
        center: anchorPoint,
        radius: touchpadPresentation.anchorIndicatorRadius,
        fillColor: rgba(1, 1, 1, Float(touchpadPresentation.anchorFillOpacity)),
        strokeColor: rgba(1, 1, 1, Float(touchpadPresentation.anchorStrokeOpacity)),
        strokeWidth: touchpadPresentation.indicatorStrokeWidth
    )
}
```

真实变化是：`Metal` 不再保留自己的 `touchpadIndicatorRadius(...)` 私有推导，后续若要调触控板视觉，只需要改 presentation 一处。

## 3. `UIViewVirtualControlsOverlayView.swift`：与 Metal 对齐到同一套共享指标

阶段四时，UIKit 路径和 Metal 路径一样，单独维护了 `touchpadCornerRadius(...)`、`touchpadIndicatorRadius(...)` 和一整套 alpha 公式。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: drawTouchpad(presentation:) / touchpadCornerRadius(...) / touchpadIndicatorRadius(...)
// 功能说明: 阶段四时 UIView 路径仍自行推导 cornerRadius、indicatorRadius、透明度和 marker 线宽。
private func drawTouchpad(presentation touchpadPresentation: TouchpadVirtualControlsPresentation) {
    let activity = touchpadPresentation.activityMagnitude
    let padPath = UIBezierPath(
        roundedRect: touchpadPresentation.padFrame,
        cornerRadius: touchpadCornerRadius(for: touchpadPresentation)
    )
    let fillColor = touchpadPresentation.isActive
        ? accentColor.withAlphaComponent(0.10 + activity * 0.08)
        : UIColor(white: 0.22, alpha: 0.10)
    let strokeColor = touchpadPresentation.isActive
        ? accentColor.withAlphaComponent(0.48 + activity * 0.24)
        : UIColor(white: 0.30, alpha: 0.42)
    // ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/UIViewVirtualControlsOverlayView.swift
// 函数/作用域: drawTouchpad(presentation:) / drawTouchpadMarker(...)
// 功能说明: UIView 路径改为完全复用 TouchpadVirtualControlsPresentation 的共享指标，与 Metal 路径保持同一视觉合同。
private func drawTouchpad(presentation touchpadPresentation: TouchpadVirtualControlsPresentation) {
    let padPath = UIBezierPath(
        roundedRect: touchpadPresentation.padFrame,
        cornerRadius: touchpadPresentation.padCornerRadius
    )
    let fillColor = touchpadPresentation.isActive
        ? accentColor.withAlphaComponent(touchpadPresentation.padFillOpacity)
        : UIColor(white: 0.22, alpha: touchpadPresentation.padFillOpacity)
    let strokeColor = touchpadPresentation.isActive
        ? accentColor.withAlphaComponent(touchpadPresentation.padStrokeOpacity)
        : UIColor(white: 0.30, alpha: touchpadPresentation.padStrokeOpacity)

    padPath.lineWidth = touchpadPresentation.padStrokeWidth
    padPath.stroke()

    if let anchorPoint = touchpadPresentation.clampedAnchorIndicatorCenter {
        drawTouchpadMarker(
            center: anchorPoint,
            radius: touchpadPresentation.anchorIndicatorRadius,
            fillColor: UIColor.white.withAlphaComponent(touchpadPresentation.anchorFillOpacity),
            strokeColor: UIColor.white.withAlphaComponent(touchpadPresentation.anchorStrokeOpacity),
            strokeWidth: touchpadPresentation.indicatorStrokeWidth
        )
    }

    if let currentPoint = touchpadPresentation.clampedCurrentIndicatorCenter {
        drawTouchpadMarker(
            center: currentPoint,
            radius: touchpadPresentation.indicatorRadius,
            fillColor: accentColor.withAlphaComponent(touchpadPresentation.indicatorFillOpacity),
            strokeColor: accentColor.withAlphaComponent(touchpadPresentation.indicatorStrokeOpacity),
            strokeWidth: touchpadPresentation.indicatorStrokeWidth
        )
    }
}
```

这一步把 UIKit 路径也拉回了单一事实来源，`touchpadCornerRadius(...)` / `touchpadIndicatorRadius(...)` 两个局部 helper 被删掉，不再和 `Metal` 路径各自漂移。

## 4. 验证结果

本轮没有新增自动化单元测试。项目当前也没有现成的 `XCTest` 测试 target / `*Tests.swift` 承载点，因此阶段五的验证以“构建回归 + iOS 启动截图矩阵 + 当前代码路径复核”为主。

```bash
# 文件路径: GameEngine_Ver_2/Runtime/Rendering/VirtualControlsPresentation.swift 等 3 个阶段五相关文件
# 函数/命令: ReadLints
# 功能说明: 检查阶段五涉及的共享 presentation / Metal / UIView 清理文件是否引入新的 IDE 诊断。
No linter errors found.
```

```bash
# 文件路径: 项目根目录
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" -derivedDataPath "build/stage5_validation_ios" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 产出固定路径的 iOS Simulator app，为后续 4 组组合启动/截图验证复用同一构建产物。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 项目根目录
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" -derivedDataPath "build/stage5_validation_macos" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 确认 macOS 路径未被本轮触控板收口改动破坏。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 项目根目录
# 函数/命令: xcrun simctl launch / screenshot（4 组组合）
# 功能说明: 对同一台 iPhone Simulator 依次启动 slider+metal、slider+uiView、touchpad+metal、touchpad+uiView 四组组合，并各自截图留档。
shaunyu.GameEngine-Ver-2: 74104
Wrote screenshot to: build/stage5_validation_artifacts/ios_slider_metal.png
shaunyu.GameEngine-Ver-2: 74194
Wrote screenshot to: build/stage5_validation_artifacts/ios_slider_uiview.png
shaunyu.GameEngine-Ver-2: 74317
Wrote screenshot to: build/stage5_validation_artifacts/ios_touchpad_metal.png
shaunyu.GameEngine-Ver-2: 74440
Wrote screenshot to: build/stage5_validation_artifacts/ios_touchpad_uiview.png
```

本轮截图级验证的实际观察结果如下：

1. `ios_slider_metal.png` 与 `ios_slider_uiview.png` 底部都还是横向 steering + 纵向 throttle/brake 滑条，说明 slider 模式没有被阶段五清理破坏。
2. `ios_touchpad_metal.png` 与 `ios_touchpad_uiview.png` 底部都切成完整 pad 区域，没有再显示 slider 槽体和按钮，说明 touchpad 表现和输入模式保持一致。
3. 两种 `renderMode` 都能正确跟随 `inputMode` 切换视觉，而不是出现“输入已切到 touchpad、画面仍是 slider”的错位。

需要如实说明的边界是：当前 CLI 环境下没有继续做自动拖拽手势合成，因此“向下拖动不刹车”、“touchEnded / touchCancelled 后立即归零”、“键盘刹车与 touchpad 共存”这几项，本轮是通过现有 `TouchpadVirtualControlsDriver` / `VehicleInputMappingSystem` 的代码路径复核确认，没有做录制式交互回放。

## 结论

阶段五已经完成两部分目标：

1. 代码层把 `touchpad` 的共享视觉/几何规则从 `Metal` 与 `UIView` 两条渲染链里收口回 `TouchpadVirtualControlsPresentation`，解决了阶段四残留的重复逻辑问题。
2. 验证层完成了 iOS Simulator / macOS 构建回归，以及 `slider + metal`、`slider + uiView`、`touchpad + metal`、`touchpad + uiView` 四组 iOS 组合的启动截图验证，确认两种模式的视觉切换已经和输入语义对齐。
