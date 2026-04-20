# 20260420_184839_stage2_viewport_geometry_and_steering_indicator_layout

## 记录范围

- 本文件如实记录 `@.cursor/plans/方向弧hud计划_672eb3b6.plan.md` 的“阶段 2：新增基于 gameplay viewport 的布局解析层”实施后，工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260420_184839` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、`git diff --stat`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 输出，但没有直接粘贴原始 `git diff`。
- 本轮实际代码改动集中在 `3` 个文件：
  - `GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift`
  - `GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift`
- 本轮**没有**进入 Metal renderer / shader、`iOSViewController` overlay 装配阶段，也**没有**提交代码。

## 当前改动概览

```bash
# 文件路径: 本轮阶段2记录生成前的工作区状态
# 函数/命令: git status --short
# 功能说明: 生成本记录前，当前未提交改动由 1 个已跟踪文件修改 + 2 个新文件新增组成。
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
?? GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift
?? GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
```

```bash
# 文件路径: 本轮阶段2差异统计
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift" "GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift" "GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift"
# 功能说明: 统计阶段2在已跟踪文件上的实际增量规模；由于其中 2 个文件是新建未跟踪文件，这里只会显示已跟踪文件的重构差异。
 .../InputSemantics/VirtualControlsLayout.swift     | 54 ++--------------------
 1 file changed, 3 insertions(+), 51 deletions(-)
```

从当前 changes 看，这一轮并没有开始画半透明弧和红色小三角，而是先把“**gameplay viewport 几何解析**”这一层从输入布局里抽成共享能力，再在其上新增独立的 steering indicator 布局 resolver。

也就是说，这次修改解决的是：

- 哪一套代码负责把 `ViewportLayout` 的像素矩形映射成逻辑坐标
- 如何让虚拟控件和未来方向弧 HUD 共用同一套 viewport/safe-area 几何语义
- 方向弧 HUD 在 gameplay viewport 下方中间的几何数据应该由谁提前解出来

## 1. `ViewportLayoutGeometry.swift`：把 viewport 像素到逻辑坐标的换算抽成共享 helper

在修改前，`VirtualControlsLayout` 自己持有一整套私有 helper，用来做：

- `ViewportDescriptor.rectPxTopLeft` -> 逻辑 `CGRect`
- 和 safe area 交集后的有效布局区域

这意味着如果阶段2再单独做方向弧布局，很容易复制一份几乎相同的数学，导致后续输入层和 HUD 布局层漂移。

修改前，没有专门的共享文件承接这一层：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift
// 函数/作用域: 新文件（阶段2前不存在）
// 修改前功能: 无此文件，viewport 像素到逻辑坐标的换算逻辑散落在具体布局实现内部。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift
// 函数/作用域: ViewportLayoutGeometry.resolvedViewport / logicalViewportFrame / effectiveLayoutBounds / safeAreaFrame
// 修改后功能: 把 viewport 解析、像素到逻辑坐标换算、safe-area 裁剪统一收口为共享 helper，供输入布局和未来 steering HUD 布局复用。
enum ViewportLayoutGeometry {
    static func resolvedViewport(
        for viewportID: ViewportID,
        in viewportLayout: ViewportLayout
    ) -> ViewportDescriptor? {
        viewportLayout.viewport(for: viewportID) ?? viewportLayout.mainViewport
    }

    static func logicalViewportFrame(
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

    static func effectiveLayoutBounds(
        viewportFrame: CGRect,
        presentation: PresentationState
    ) -> CGRect {
        let safeFrame = safeAreaFrame(from: presentation)
        let clippedSafeViewport = viewportFrame.intersection(safeFrame)
        return (clippedSafeViewport.width > 0 && clippedSafeViewport.height > 0)
            ? clippedSafeViewport
            : viewportFrame
    }
}
```

这一步的关键点是：

1. **收口坐标语义**
   - viewport 仍然使用 `rectPxTopLeft`
   - 逻辑布局仍然使用 `PresentationState.logicalSize`
   - safe-area 裁剪仍然建立在现有 `PresentationState.safeAreaInsets` 上

2. **收口 fallback 规则**
   - `resolvedViewport(...)` 统一了“优先指定 viewport，缺失时回退 `mainViewport`”这一策略
   - 后续 steering indicator 可以直接沿用同一条规则去找 `.gameplay`

3. **避免后续重复数学**
   - 阶段2开始后，输入层和 HUD 布局层不再需要各写一份 viewport 几何换算

所以，这一新文件的价值不在 UI 表面，而在于把 gameplay viewport 的几何解释先冻成共享基础设施。

## 2. `VirtualControlsLayout.swift`：从私有几何逻辑切换到共享 helper

在修改前，`VirtualControlsLayout.make(...)` 自己负责：

- 找 viewport
- 计算 `logicalViewportFrame`
- 计算 `effectiveLayoutBounds`

而且这两段 helper 完全是 `VirtualControlsLayout` 的私有实现。阶段2如果不先改这里，后续 steering indicator 布局就只能复制代码。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数/作用域: make(...) / logicalViewportFrame(...) / effectiveLayoutBounds(...)
// 修改前功能: 虚拟控件布局自己维护 viewport 像素到逻辑坐标以及 safe-area 裁剪逻辑，无法直接被 steering HUD 布局复用。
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
    // ... 后续继续基于 layoutBounds 生成 slider 布局 ...
}

private static func logicalViewportFrame(
    for viewport: ViewportDescriptor,
    presentation: PresentationState
) -> CGRect? {
    // ... 省略原来的像素到逻辑坐标换算 ...
}

private static func effectiveLayoutBounds(
    viewportFrame: CGRect,
    presentation: PresentationState
) -> CGRect {
    // ... 省略原来的 safe-area 裁剪 ...
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
// 函数/作用域: make(...)
// 修改后功能: 虚拟控件布局改为直接复用共享的 ViewportLayoutGeometry，确保输入层与 steering HUD 布局共享同一套 viewport 几何解释。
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
          let layoutBounds = ViewportLayoutGeometry.effectiveLayoutBounds(
              for: viewportID,
              in: viewportLayout,
              presentation: presentation
          ) else {
        return nil
    }

    // ... 后续继续基于 layoutBounds 生成 slider 布局 ...
}
```

这一改动的核心不是“少写了几行”，而是：

1. **把 `VirtualControlsLayout` 从几何实现者降回几何消费者**
   - 它继续负责控件布局
   - 但不再自己定义 viewport 几何解释

2. **让阶段2的新 steering indicator 布局可以放心站在同一套 helper 上**
   - 后面如果 `.gameplay`、`.main`、safe area 的解释需要修，只改共享 helper 就够了

3. **把重构范围限制在计划边界内**
   - 没改输入语义
   - 没改触摸 hit-test
   - 没改 Metal 控件渲染

所以，这一部分本质上是为了后面的方向弧 HUD 立地基，而不是在功能上直接改变虚拟控件表现。

## 3. `SteeringIndicatorLayout.swift`：新增独立 gameplay viewport 布局 resolver

在修改前，并没有 steering indicator 的专用布局文件：

- `RaceHUDLayoutResolver` 只按全屏 safe area 解析 lap/time/restart HUD
- 它不认识 `.gameplay` viewport
- 也不会提前算方向弧的弧心、半径、游标角度等几何数据

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: 新文件（阶段2前不存在）
// 修改前功能: 无此文件，方向弧 HUD 还没有独立的 gameplay viewport 布局解析层。
// 无此文件。
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
// 函数/作用域: SteeringIndicatorResolvedLayout / SteeringIndicatorLayoutResolver.resolve(...)
// 修改后功能: 新增独立 steering indicator 布局解析层，基于 gameplay viewport 输出弧带和游标后续渲染所需的几何结果。
struct SteeringIndicatorResolvedLayout: Equatable {
    var viewportFrame: CGRect
    var layoutBounds: CGRect
    var steeringInput: CGFloat
    var arcCenter: CGPoint
    var arcRadius: CGFloat
    var arcThickness: CGFloat
    var arcStartAngleRadians: CGFloat
    var arcEndAngleRadians: CGFloat
    var indicatorAngleRadians: CGFloat
    var indicatorCenter: CGPoint
    var indicatorSize: CGFloat
}

enum SteeringIndicatorLayoutResolver {
    private static let topCenterAngleRadians: CGFloat = -.pi / 2
    private static let arcSweepRadians: CGFloat = (.pi * 2) / 3

    static func resolve(
        indicator: RenderSteeringIndicatorSnapshot,
        presentation: PresentationState,
        viewportLayout: ViewportLayout
    ) -> SteeringIndicatorResolvedLayout? {
        guard let viewport = ViewportLayoutGeometry.resolvedViewport(
            for: .gameplay,
            in: viewportLayout
        ),
        let viewportFrame = ViewportLayoutGeometry.logicalViewportFrame(
            for: viewport,
            presentation: presentation
        ) else {
            return nil
        }

        let layoutBounds = ViewportLayoutGeometry.effectiveLayoutBounds(
            viewportFrame: viewportFrame,
            presentation: presentation
        )
        guard layoutBounds.width > 0, layoutBounds.height > 0 else {
            return nil
        }

        let steeringInput = clamped(CGFloat(indicator.steeringInput), min: -1, max: 1)
        let arcThickness: CGFloat = 12
        let indicatorSize = clamped(min(layoutBounds.width, layoutBounds.height) * 0.032, min: 12, max: 14)
        let bottomMargin = clamped(min(layoutBounds.width, layoutBounds.height) * 0.04, min: 14, max: 18)
        // ... 省略半径、弧角和游标中心的计算 ...
        return SteeringIndicatorResolvedLayout(
            viewportFrame: viewportFrame.integral,
            layoutBounds: layoutBounds.integral,
            steeringInput: steeringInput,
            arcCenter: arcCenter,
            arcRadius: arcRadius,
            arcThickness: arcThickness,
            arcStartAngleRadians: arcStartAngleRadians,
            arcEndAngleRadians: arcEndAngleRadians,
            indicatorAngleRadians: indicatorAngleRadians,
            indicatorCenter: indicatorCenter,
            indicatorSize: indicatorSize
        )
    }
}
```

这里阶段2真正冻结下来的，是一组后续 renderer 可以直接消费的几何契约：

1. **viewport 选择规则**
   - 优先 `.gameplay`
   - 缺失时回退 `mainViewport`
   - 这和 3D scene 的 viewport 选择语义对齐

2. **布局锚点**
   - 用 `layoutBounds.maxY` 作为 gameplay 区域下沿
   - 弧形与三角形都围绕这个底部中线展开

3. **默认视觉参数**
   - 弧跨度固定为 `120°`
   - 厚度固定 `12pt`
   - 底边距通过 `14~18pt` clamp
   - 小三角尺寸通过 `12~14pt` clamp

4. **数值语义**
   - `indicator.steeringInput` 进入布局层后再次 clamp 到 `[-1, 1]`
   - `0` 对应弧顶中点
   - 左右输入决定游标沿弧左右偏移

所以，这一新文件并不是渲染代码，而是把“方向弧画在哪里、弧多大、游标落哪儿”先在 CPU 侧稳定描述出来。

## 4. 阶段2明确没有做的事

这次修改**没有**进入下面这些层：

- `SteeringIndicatorMetalRenderer`
- `SteeringIndicatorMetalPipeline`
- `SteeringIndicator.metal`
- `iOSViewController` 的 overlay renderer 装配
- `CombinedMetalFrameDrawer` 的 overlay 顺序调整

也就是说，本阶段只把“共享 viewport 几何基础设施”和“独立方向弧布局解析层”立住，严格停在计划里的阶段2边界，没有提前进入渲染实现阶段。

## 5. 验证结果

### 5.1 静态检查

```bash
# 文件路径: 阶段2相关文件的静态检查摘要
# 函数/命令: ReadLints
# 功能说明: 检查本轮新增/修改的几何 helper、虚拟控件布局和 steering indicator 布局文件是否引入新的 lints。
ReadLints(
  GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift,
  GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift,
  GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
)
=> No linter errors found.
```

### 5.2 编译回归

```bash
# 文件路径: 阶段2的构建验证摘要
# 函数/命令: xcodebuild
# 功能说明: 验证共享 viewport 几何 helper 与 steering indicator 布局层接入后，macOS / iOS Debug 目标仍可编译通过。
xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
=> ** BUILD SUCCEEDED **

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
=> ** BUILD SUCCEEDED **
```

本轮构建日志里仍能看到一些已有 warning，例如：

- `CarPreviewEngine.swift` 的 actor-isolation warning
- `TriangleDemoEngine.swift` 的 actor-isolation warning
- `appintentsmetadataprocessor` 的 metadata skipped warning

这些 warning 在本轮修改前已经存在，不是这次阶段2新增的 viewport helper / steering layout 改动引入的问题。

## 6. 结论

这次阶段2的实质不是“开始显示方向弧”，而是把它显示前必须统一的布局语义先固定下来：

- **已完成**
  - 新增共享 `ViewportLayoutGeometry`
  - 把 viewport 像素到逻辑坐标、safe-area 裁剪从输入布局中抽出为共享 helper
  - 让 `VirtualControlsLayout` 改为复用共享 helper
  - 新增 `SteeringIndicatorResolvedLayout`
  - 新增 `SteeringIndicatorLayoutResolver.resolve(...)`
  - 把 gameplay viewport 下方中间的弧/游标几何规则正式固定下来
  - 完成 lints、macOS build、iOS build 回归

- **本轮没有做**
  - 没有新增 Metal renderer / pipeline / shader
  - 没有改 `iOSViewController`
  - 没有改 overlay 顺序
  - 没有改输入语义
  - 没有提交代码

到生成本记录前，工作区里与本轮阶段2直接相关的 changes 由 `1` 个已跟踪文件修改和 `2` 个新文件新增组成；生成本记录后，本文件会作为新的 `commit_records` 条目额外出现。

## 7. 生成记录后的工作区状态

```bash
# 文件路径: 生成本记录文件后的工作区状态
# 函数/命令: git status --short
# 功能说明: 如实保留新增本记录后，工作区出现的额外未跟踪 markdown 条目。
 M GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift
?? GameEngine_Ver_2/Runtime/Display/ViewportLayoutGeometry.swift
?? GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift
?? commit_records/20260420_184839_stage2_viewport_geometry_and_steering_indicator_layout.md
```
