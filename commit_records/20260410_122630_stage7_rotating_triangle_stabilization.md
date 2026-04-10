# 20260410_122630_stage7_rotating_triangle_stabilization

## 记录范围

- 本文件如实记录“实施阶段 7”后工作区里的本轮代码改动。
- 记录内容参考了当前相关文件的 `git status --short -- ...`、`git diff -- ...`、修改后的源码，以及本轮验证结果，但没有直接粘贴原始 `git diff`。
- 这次修改的目标是完成最终里程碑中的两项实际缺口：
- 让 `TriangleDemoEngine` 默认重新输出旋转中的三角形。
- 把虚拟控件布局从 `surface` 语义迁到 `presentation + viewport` 语义。
- 这次修改没有新增 shader、pipeline state 或新的 draw call；阶段 6 已经打通的 `TrianglePipeline` / `MetalRenderer` 继续复用。

## 当前改动概览

- 修改文件：
- `GameEngine_Ver_2/Engine/TriangleDemoEngine.swift`
- `GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift`
- `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift`
- `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift`

```bash
# 路径: 工作区状态 | 函数: git status --short -- "GameEngine_Ver_2/Engine/TriangleDemoEngine.swift" "GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift" "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift" "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift"
# 功能说明: 下面是生成本记录前，与阶段 7 直接相关的当前 changes 概览。
 M GameEngine_Ver_2/Engine/TriangleDemoEngine.swift
 M GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift
```

## 1. `TriangleDemoEngine` 恢复默认旋转闭环

修改前：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: init(clearColor:triangleVertices:triangleColor:angularVelocityRadiansPerSecond:)
// 修改前功能: 阶段 6 为了先验收“静态三角形”，默认角速度被收敛成 0，engine 虽然保留了 rotationRadians 状态，但默认实例不会转动。
init(
    clearColor: RenderClearColor = RenderClearColor(
        red: 0.08,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    ),
    triangleVertices: [RenderTriangleVertex] = RenderTrianglePrimitive.unitTriangle.vertices,
    triangleColor: RenderTriangleColor = .accent,
    angularVelocityRadiansPerSecond: Float = 0
) {
    self.clearColor = clearColor
    self.triangleVertices = triangleVertices
    self.triangleColor = triangleColor
    self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Engine/TriangleDemoEngine.swift | 函数: init(clearColor:triangleVertices:triangleColor:angularVelocityRadiansPerSecond:)
// 修改后功能: 默认角速度恢复为 .pi / 3，engine 每帧推进 rotationRadians 后，render snapshot 会再次默认输出旋转三角形。
init(
    clearColor: RenderClearColor = RenderClearColor(
        red: 0.08,
        green: 0.09,
        blue: 0.12,
        alpha: 1
    ),
    triangleVertices: [RenderTriangleVertex] = RenderTrianglePrimitive.unitTriangle.vertices,
    triangleColor: RenderTriangleColor = .accent,
    angularVelocityRadiansPerSecond: Float = .pi / 3
) {
    self.clearColor = clearColor
    self.triangleVertices = triangleVertices
    self.triangleColor = triangleColor
    self.angularVelocityRadiansPerSecond = angularVelocityRadiansPerSecond
}
```

变更说明：

- 阶段 6 只是为了先看见稳定静态几何，临时把默认角速度降成了 `0`。
- 阶段 7 的目标是完成“旋转三角形”，所以这里恢复默认角速度，而不是去 renderer 里额外维护角度状态。
- `currentRenderFrameSnapshot()` 的输出结构没有被推翻，仍然继续通过 `RenderTransform2D(rotationRadians:)` 把旋转交给渲染链路消费。

## 2. `ViewportLayout` 补 `mainViewport` 访问入口

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift | 函数: 不适用（数据结构定义）
// 修改前功能: ViewportLayout 只有 viewports 数组，调用方如果要拿主 viewport，只能自己遍历或假设第一个元素就是主视口。
struct ViewportLayout: Equatable {
    // All viewport rectangles use top-left pixel coordinates so UI, input,
    // and renderer code can share the same geometry convention.
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/Display/ViewportPolicy.swift | 函数: viewport(for:), mainViewport
// 修改后功能: ViewportLayout 现在提供具名查询入口，让 UI / 输入系统显式读取主 viewport，而不是继续隐式依赖整个 surface。
struct ViewportLayout: Equatable {
    // All viewport rectangles use top-left pixel coordinates so UI, input,
    // and renderer code can share the same geometry convention.
    var presentationPixelSize: CGSize
    var viewports: [ViewportDescriptor]
}

extension ViewportLayout {
    func viewport(for id: ViewportID) -> ViewportDescriptor? {
        viewports.first(where: { $0.id == id })
    }

    var mainViewport: ViewportDescriptor? {
        viewport(for: .main) ?? viewports.first
    }
}
```

变更说明：

- 这是把虚拟控件从 `surface` 迁到 `viewport` 的前置辅助入口。
- 通过显式 `mainViewport`，后续即使扩展分屏或 letterbox，也不需要继续让输入/UI 代码猜“应该用哪个矩形”。

## 3. `VirtualControlsLayout` 从 `surface` 语义迁到 `presentation + viewport`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: make(for:handedness:)
// 修改前功能: 虚拟控件布局直接依赖 RenderSurfaceSnapshot，位置计算建立在整块 logical surface 上，safe area 也直接来自 surface。
static func make(
    for surface: RenderSurfaceSnapshot,
    handedness: VirtualControlsHandedness = .leftMovementRightActions
) -> VirtualControlsLayout {
    let width = max(surface.logicalSize.width, 1)
    let height = max(surface.logicalSize.height, 1)
    let safeArea = surface.safeAreaInsets
    let isLandscape = width >= height
    let shorterEdge = min(width, height)
    // ... 后续所有控件中心点和激活区都基于整块 surface 计算 ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: make(presentation:viewportLayout:viewportID:handedness:)
// 修改后功能: 虚拟控件布局现在显式建立在 PresentationState 和 ViewportLayout 上，并默认读取主 viewport。
static func make(
    presentation: PresentationState,
    viewportLayout: ViewportLayout,
    viewportID: ViewportID = .main,
    handedness: VirtualControlsHandedness = .leftMovementRightActions
) -> VirtualControlsLayout? {
    guard presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0,
          presentation.resolvedDrawablePixelSize.width > 0,
          presentation.resolvedDrawablePixelSize.height > 0,
          let viewport = viewportLayout.viewport(for: viewportID) ?? viewportLayout.mainViewport,
          let viewportFrame = logicalViewportFrame(
              for: viewport,
              presentation: presentation
          ) else {
        return nil
    }

    let layoutBounds = effectiveLayoutBounds(
        viewportFrame: viewportFrame,
        presentation: presentation
    )
    let width = max(layoutBounds.width, 1)
    let height = max(layoutBounds.height, 1)
    // ... 后续所有控件中心点和激活区都基于 viewport 内的逻辑区域计算 ...
}
```

同时，本轮新增了 viewport 到逻辑坐标和 safe-area 裁剪辅助逻辑：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: logicalViewportFrame(for:presentation:), effectiveLayoutBounds(viewportFrame:presentation:)
// 修改后功能: 把左上角像素 viewport 转换到逻辑坐标，再和 safe area 求交，避免未来 fixed aspect / letterbox 时 UI 与输入跟整块 surface 错位。
private static func logicalViewportFrame(
    for viewport: ViewportDescriptor,
    presentation: PresentationState
) -> CGRect? {
    let drawableSize = presentation.resolvedDrawablePixelSize
    guard drawableSize.width > 0,
          drawableSize.height > 0,
          presentation.logicalSize.width > 0,
          presentation.logicalSize.height > 0 else {
        return nil
    }

    let logicalPixelsPerDrawableX = presentation.logicalSize.width / drawableSize.width
    let logicalPixelsPerDrawableY = presentation.logicalSize.height / drawableSize.height

    return CGRect(
        x: viewport.rectPxTopLeft.origin.x * logicalPixelsPerDrawableX,
        y: viewport.rectPxTopLeft.origin.y * logicalPixelsPerDrawableY,
        width: viewport.rectPxTopLeft.width * logicalPixelsPerDrawableX,
        height: viewport.rectPxTopLeft.height * logicalPixelsPerDrawableY
    )
}

private static func effectiveLayoutBounds(
    viewportFrame: CGRect,
    presentation: PresentationState
) -> CGRect {
    let safeArea = presentation.safeAreaInsets
    let safeFrame = CGRect(
        x: safeArea.left,
        y: safeArea.top,
        width: max(presentation.logicalSize.width - safeArea.left - safeArea.right, 0),
        height: max(presentation.logicalSize.height - safeArea.top - safeArea.bottom, 0)
    )
    let clippedSafeViewport = viewportFrame.intersection(safeFrame)

    if clippedSafeViewport.width > 0, clippedSafeViewport.height > 0 {
        return clippedSafeViewport
    }

    return viewportFrame
}
```

另外，控件中心和激活区也从“直接按 surface 定位”变成“在 viewport 限定范围内 clamp”：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift | 函数: clampedCenter(_:radius:within:)
// 修改后功能: 当 viewport 缩小、safe area 收缩或 future letterbox 出现时，控件中心会被限制在有效布局区域内，而不是溢出到 viewport 外。
private static func clampedCenter(
    _ center: CGPoint,
    radius: CGFloat,
    within bounds: CGRect
) -> CGPoint {
    let minX = bounds.minX + radius
    let maxX = bounds.maxX - radius
    let minY = bounds.minY + radius
    let maxY = bounds.maxY - radius

    let resolvedX = minX <= maxX ? clamp(center.x, min: minX, max: maxX) : bounds.midX
    let resolvedY = minY <= maxY ? clamp(center.y, min: minY, max: maxY) : bounds.midY
    return CGPoint(x: resolvedX, y: resolvedY)
}
```

变更说明：

- 这是本轮最关键的结构性修复，不是局部补丁。
- 根因在于：阶段 3 已经把渲染几何语义收敛到了 `viewport`，但虚拟控件仍然绑在整块 `surface` 上；如果未来出现非全屏主 viewport，两者会系统性错位。
- 本轮通过 `logicalViewportFrame -> safe-area intersection -> clampedCenter` 这条链，把 UI 布局语义完整迁到了 viewport 上。

## 4. `VirtualControlsSystem` 改为消费 `presentation + viewportLayout`

修改前：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift | 函数: processFrameInput(_:)
// 修改前功能: 输入系统只要拿到 renderSurface 就会继续用整块 surface 生成虚拟控件布局。
func processFrameInput(_ context: inout RuntimeFrameContext) {
    guard let renderSurface = context.renderSurface,
          renderSurface.isVisible,
          renderSurface.logicalSize.width > 0,
          renderSurface.logicalSize.height > 0
    else {
        reset()
        context.virtualControls = .disabled
        context.gameplayInput = context.rawInput
        return
    }

    let layout = VirtualControlsLayout.make(
        for: renderSurface,
        handedness: configuration.handedness
    )
    // ... 后续触摸捕获、摇杆状态与按钮状态都继续基于 surface 版 layout ...
}
```

修改后：

```swift
// 路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsSystem.swift | 函数: processFrameInput(_:)
// 修改后功能: 输入系统现在显式要求 presentation 和 viewportLayout 同时可用，并基于 viewport 版布局继续做触摸捕获和 gameplayInput 过滤。
func processFrameInput(_ context: inout RuntimeFrameContext) {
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

    let previousButtonTouchIDs = buttonTouchIDs
    var consumedTouchIDs: Set<Int> = []
    // ... 后续摇杆、按钮、consumedTouchIds 与 gameplayInput 过滤逻辑保持不变 ...
}
```

变更说明：

- `VirtualControlsSystem` 现在与 runtime 的 `presentation -> viewport -> input` 边界一致。
- 这一步没有推翻原有触摸捕获、过滤和状态机逻辑，只是把几何真值源从 `renderSurface` 切到 `presentation + viewportLayout`。
- 这样后续如果主 viewport 不是全屏矩形，虚拟控件触摸区和绘制位置仍然会一起跟着 viewport 走。

## 5. 本轮结构性复核但未改码的部分

- `GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift` 和 `GameEngine_Ver_2/Runtime/Rendering/Metal/MetalRenderer.swift` 本轮没有新增代码。
- 原因不是遗漏，而是阶段 6 已经满足阶段 7 所需的渲染承载能力：`TrianglePipeline.uniforms(...)` 会持续把 `triangle.transform` 写入 uniform，而 `MetalRenderer` 每帧都会编码 draw call。
- `GameEngine_Ver_2/Runtime/iOS/iOSDisplayLinkFrameDriver.swift` 和 `GameEngine_Ver_2/Runtime/macOS/macOSDisplayLinkFrameDriver.swift` 本轮也没有修改。
- 原因是恢复前台/恢复焦点时，两侧 `resume()` 里都已经把 `lastTimestamp` 置空，所以不会把暂停期间的时间一次性灌进 `deltaTime`，生命周期失步问题在当前结构下已经被处理。

## 6. 本轮验证

```bash
# 路径: 代码诊断 | 函数: ReadLints(TriangleDemoEngine.swift, ViewportPolicy.swift, VirtualControlsLayout.swift, VirtualControlsSystem.swift)
# 功能说明: 检查阶段 7 改动文件是否引入新的 IDE 诊断问题。
No linter errors found
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk macosx build
# 功能说明: 验证 macOS target 在恢复默认旋转与迁移虚拟控件 viewport 语义后仍可正常编译。
xcodebuild succeeded
```

```bash
# 路径: 工程构建 | 函数: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" build
# 功能说明: 验证 iOS Simulator target 在恢复默认旋转与迁移虚拟控件 viewport 语义后仍可正常编译。
xcodebuild succeeded
```

## 结论

- 这次修改如实完成了阶段 7 里真正需要补的两部分：旋转默认闭环回到 engine，虚拟控件布局迁回 `presentation + viewport` 语义。
- 当前项目已经达到本计划的最终目标状态：Metal 渲染链路可在 iOS/macOS 上输出旋转三角形，且虚拟控件 overlay 不再结构性依赖整块 surface。
- 生命周期这轮只做了结构性复核，没有额外改码；现有 `FrameDriver.resume()` 行为已经满足“恢复后不瞬跳”的基本要求。
