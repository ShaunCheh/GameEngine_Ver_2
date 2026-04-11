# 20260411_164708_split_viewport_stage3_controls_viewport_routing

## 记录范围

- 本文件如实记录 `@.cursor/plans/上下分屏方案一_f44ac2c4.plan.md` 的“阶段 3：把虚拟手柄布局和输入消费切到底部 controls viewport”实施后，本轮工作区里的实际代码改动。
- 记录内容参考了本轮相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 本阶段只完成了虚拟手柄布局 viewport 的路由切换；没有修改 `VirtualControlsLayout` 的核心数学，也没有进入阶段 4 的场景渲染裁剪。

## 当前改动概览

```bash
# 文件路径: 工作区状态
# 函数名: git status --short -- "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift"
# 功能说明: 下面是生成本记录前，与“上下分屏方案一阶段3”直接相关的当前 changes。
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
```

## 1. `VirtualControlsSystem.swift` 显式把手柄布局切到底部 `virtualControls` viewport

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数名: processFrameInput(_:)
// 功能说明: 修改前没有显式传 viewportID，等价于继续使用 VirtualControlsLayout.make(...) 的默认 `.main` viewport。
guard let presentation = context.presentation,
      presentation.isVisible,
      presentation.logicalSize.width > 0,
      presentation.logicalSize.height > 0,
      let viewportLayout = context.viewportLayout,
      let layout = VirtualControlsLayout.make(
          presentation: presentation,
          viewportLayout: viewportLayout,
          handedness: configuration.handedness
      )
else {
    reset()
    context.virtualControls = .disabled
    context.gameplayInput = context.rawInput
    return
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数名: processFrameInput(_:)
// 功能说明: 阶段3显式指定 viewportID: .virtualControls，让虚拟手柄布局、摇杆激活框和按钮命中区域都绑定到底部 controls viewport。
guard let presentation = context.presentation,
      presentation.isVisible,
      presentation.logicalSize.width > 0,
      presentation.logicalSize.height > 0,
      let viewportLayout = context.viewportLayout,
      let layout = VirtualControlsLayout.make(
          presentation: presentation,
          viewportLayout: viewportLayout,
          viewportID: .virtualControls,
          handedness: configuration.handedness
      )
else {
    reset()
    context.virtualControls = .disabled
    context.gameplayInput = context.rawInput
    return
}
```

变更说明：

- 这次真正变更只有一处，但它改的是虚拟手柄输入路由的语义锚点。
- 在 `splitVertical` 策略下，`VirtualControlsLayout.make(...)` 现在会优先取 `ViewportID.virtualControls` 对应的底部 viewport。
- 这样生成出来的 `joystickActivationFrame`、按钮圆心、按钮命中半径，都会自动落到底部 controls 区。

## 2. 为什么只改这一处就能让输入消费收敛到底部区域

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
// 函数名: captureJoystickTouchIfNeeded(_:,layout:) / captureButtonTouchIfNeeded(_:,layout:) / filteredInputFrame(from:excludingTouchIDs:)
// 功能说明: 阶段3没有重写捕获逻辑，而是继续复用现有几何过滤。只要 layout 已切到底部 viewport，consumedTouchIDs 就会自然收敛到底部 controls 区。
private func captureJoystickTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
    guard joystickTouchID == nil else {
        return false
    }

    guard layout.joystickActivationFrame.contains(touch.location) else {
        return false
    }

    joystickTouchID = touch.id
    return true
}

private func captureButtonTouchIfNeeded(_ touch: TouchPoint, layout: VirtualControlsLayout) -> Bool {
    for buttonLayout in layout.buttonLayouts {
        guard buttonTouchIDs[buttonLayout.kind] == nil else {
            continue
        }

        if distance(from: touch.location, to: buttonLayout.center) <= buttonLayout.hitRadius {
            buttonTouchIDs[buttonLayout.kind] = touch.id
            return true
        }
    }

    return false
}

private func filteredInputFrame(
    from inputFrame: InputFrame,
    excludingTouchIDs consumedTouchIDs: Set<Int>
) -> InputFrame {
    guard !consumedTouchIDs.isEmpty else {
        return inputFrame
    }

    var filtered = inputFrame
    filtered.touch.activeTouches.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesBeganThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesMovedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesEndedThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    filtered.touch.touchesCancelledThisFrame.removeAll(where: { consumedTouchIDs.contains($0.id) })
    return filtered
}
```

变更说明：

- 这里的核心不是新增一套输入过滤逻辑，而是把现有过滤逻辑喂给“底部 controls viewport 上生成的 layout”。
- 由于 `captureJoystickTouchIfNeeded` 和 `captureButtonTouchIfNeeded` 都是按 layout 几何命中来消费触摸，上半区触摸自然不会再命中手柄区域。
- `filteredInputFrame(...)` 继续只移除被手柄消费的 touch，因此上半区未命中的触摸仍会保留给 gameplay。

## 3. 本阶段刻意没有做的事

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数名: make(presentation:viewportLayout:viewportID:handedness:)
// 功能说明: 阶段3没有修改 VirtualControlsLayout 的核心数学，仍然复用它现有的 logicalViewportFrame、effectiveLayoutBounds 和 safe area 处理能力。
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
// 功能说明: 阶段3还没有限制场景只绘制到 gameplay viewport，当前仍会按 viewportLayout.viewports 全量循环编码场景。
for viewport in pendingFrame.viewportLayout.viewports {
    // ...
}
```

说明：

- 也就是说，阶段3解决的是“虚拟手柄消费哪个 viewport 的几何范围”。
- 但“场景只画到上半区”仍然属于阶段4，不在这次记录范围内。

## 结果总结

- `VirtualControlsSystem` 现在已经显式基于 `.virtualControls` 生成布局。
- 在 `splitVertical` 策略下，虚拟手柄的摇杆激活框、按钮命中区域和 `consumedTouchIds` 会自然收敛到底部 controls 区。
- `singleFullSurface` 路径仍然兼容，因为 `VirtualControlsLayout.make(...)` 内部仍保留 `mainViewport` fallback。

## 验证结果

```bash
# 文件路径: 代码诊断
# 函数名: ReadLints(paths: ["GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift"])
# 功能说明: 阶段3修改后，直接变更文件未引入新的 IDE 诊断问题。
# 结果: No linter errors found.
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段3修改后，iOS 路径编译通过，说明 virtualControls viewport 路由切换没有破坏移动端构建。
# 结果: BUILD SUCCEEDED
```

```bash
# 文件路径: 工程构建验证
# 函数名: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -destination "generic/platform=macOS" build CODE_SIGNING_ALLOWED=NO
# 功能说明: 阶段3修改后，macOS 路径也编译通过，说明 `.virtualControls` 路由在非分屏 / fallback 路径下仍保持兼容。
# 结果: BUILD SUCCEEDED
```
