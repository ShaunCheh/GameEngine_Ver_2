---
name: 方向弧HUD计划
overview: 为赛车模式新增独立的转向指示 HUD：在 3D gameplay viewport 下方中间绘制半透明弧带和红色小三角，第一版显示 `steeringInput`，保持其与现有 `raceHUD`、虚拟控件和 3D 场景链路解耦。计划遵循现有 `GameRuntime -> RenderFrameSnapshot -> MetalComposableRenderer -> CombinedMetalFrameDrawer` 主链，不新增 UIKit 旁路。
todos:
  - id: freeze-steering-contract
    content: 冻结独立 SteeringIndicator contract 与 snapshot 装配边界
    status: pending
  - id: viewport-layout-resolver
    content: 设计并落地基于 gameplay viewport 的逻辑布局解析
    status: pending
  - id: metal-renderer-pipeline
    content: 新增 SteeringIndicator Metal renderer、pipeline 与 shader
    status: pending
  - id: ios-overlay-assembly
    content: 把新 renderer 接入 iOS combined overlay 顺序并定义层级
    status: pending
  - id: validation-regression
    content: 验证 split/single viewport、构建与视觉行为一致性
    status: pending
isProject: false
---

# 独立转向指示 HUD 分阶段计划

## 固定决策

- 指示器采用**独立 renderer 路线**，不并入现有 `raceHUD`，也不复用 UIKit 旁路。
- 第一版显示 `steeringInput`，语义固定为：`-1 -> 弧左端`、`0 -> 中间`、`+1 -> 弧右端`。
- 布局锚点固定为 **3D gameplay viewport 的下方中间**；若当前布局没有 `.gameplay` viewport，则回退到 `mainViewport`，和 [GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift) 的场景 viewport 选择规则保持一致。
- 继续走现有 `CombinedMetalFrameDrawer` 单 command buffer / 单 present 主链，不新增第二套 onscreen pass。
- 第一版仅做显示，不做 hit-test、不回传输入。

```mermaid
flowchart LR
    RaceWorld["RaceWorld<br/>playerCar.steeringInput"]
    SceneAssembler["RacingSceneAssembler<br/>组装 steeringIndicator snapshot"]
    RenderSnapshot["RenderFrameSnapshot<br/>独立 steeringIndicator contract"]
    LayoutResolver["SteeringIndicatorLayoutResolver<br/>gameplay viewport -> 逻辑布局"]
    MetalRenderer["SteeringIndicatorMetalRenderer<br/>pending frame 缓存"]
    MetalPipeline["SteeringIndicatorMetalPipeline<br/>半透明弧带 + 红色小三角"]
    CombinedDrawer["CombinedMetalFrameDrawer<br/>scene 后叠加 overlay"]

    RaceWorld --> SceneAssembler
    SceneAssembler --> RenderSnapshot
    RenderSnapshot --> MetalRenderer
    MetalRenderer --> LayoutResolver
    LayoutResolver --> MetalPipeline
    MetalPipeline --> CombinedDrawer
```

## 阶段 1：冻结 renderer-facing contract 与数据来源

- 在 [GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift](GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift) 新增独立的 `RenderSteeringIndicatorSnapshot`（或等价命名），并作为 `RenderFrameSnapshot` 的并列可选字段，而不是扩进 `RenderRaceHUDSnapshot`。
- contract 第一版只保留最小必需字段：
  - 显示值：`steeringInput`
  - 可见性：可选，或直接以 `nil` 表示不显示
  - 若布局完全由 resolver 推导，可不在 contract 里放 frame
- 在 [GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift](GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift) 中新增 `steeringIndicatorSnapshot(from:)`，从 `world.playerCar.steeringInput` 组装 snapshot，并挂到 `makeRenderFrameSnapshot(from:)` 的返回值中。
- 保持 [GameEngine_Ver_2/Engine/CarPreviewEngine.swift](GameEngine_Ver_2/Engine/CarPreviewEngine.swift) 等非赛车路径继续返回 `nil`，不让 preview 路径被强行拉入赛车 HUD 语义。

计划依据：当前赛车 HUD 也是由 assembler 从 world 组装后塞进 `RenderFrameSnapshot`，说明独立 overlay contract 的正式接入点已经存在，见 [GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift](GameEngine_Ver_2/Engine/Racing/RacingSceneAssembler.swift) 与 [GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift](GameEngine_Ver_2/Runtime/Rendering/RenderFrameSnapshot.swift)。

## 阶段 2：新增基于 gameplay viewport 的布局解析层

- 新增 [GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift](GameEngine_Ver_2/Runtime/Rendering/SteeringIndicatorLayout.swift)，定义类似 `SteeringIndicatorResolvedLayout` / `SteeringIndicatorLayoutResolver` 的专用布局模块。
- 该 resolver 同时依赖：
  - `PresentationState`
  - `ViewportLayout`
  - `RenderSteeringIndicatorSnapshot`
- 布局规则采用现有 viewport 语义：
  - 优先读取 `viewportLayout.viewport(for: .gameplay)`
  - 缺失时回退 `viewportLayout.mainViewport`
  - 将该 viewport 的**drawable 像素矩形**映射成**逻辑坐标矩形**
  - 再在该逻辑矩形的下沿中点推导弧带与小三角位置
- 这一步尽量复用 [GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift](GameEngine_Ver_2/Runtime/InputSemantics/VirtualControlsLayout.swift) 里已有的“像素 viewport -> 逻辑 frame”与 safe-area 裁剪思路，避免 steering indicator 和虚拟控件各写一套映射公式。
- 默认视觉参数在 resolver 或等价配置常量中冻结：
  - 弧跨度：`120°`
  - 弧带厚度：`12pt`
  - 底边距：`14~18pt`
  - 小三角尺寸：`12~14pt`

计划依据：当前 [GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift](GameEngine_Ver_2/Runtime/Rendering/RaceHUDLayout.swift) 只按 safe area 解析全屏 HUD，不认识 gameplay viewport；而 `CombinedMetalFrameEnvelope` 已经把 `viewportLayout` 下发给 overlay renderers，因此新的 steering 布局应显式消费它。

## 阶段 3：新增独立 Metal renderer / pipeline / shader

- 新增 [GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalRenderer.swift)，职责镜像现有 `RaceHUDMetalRenderer`：
  - `renderFrame(_:)` 从 `context.renderFrameSnapshot?.steeringIndicator` 读取 snapshot
  - 用 `frameIndex` 缓存 pending frame
  - `encodePendingFrame(matching:into:)` 中把 `snapshot + envelope` 交给 pipeline
- 新增 [GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/SteeringIndicatorMetalPipeline.swift)，职责包括：
  - 用 `envelope.viewportLayout + presentation` 解析 gameplay 布局
  - 生成弧带和小三角所需的 uniform / 顶点数据
  - 维持 overlay depth state：`compare = .always`、`depthWrite = false`
  - 配置 alpha blending，保证弧带半透明叠加在 3D 场景上
- 新增 [GameEngine_Ver_2/Shaders/SteeringIndicator.metal](GameEngine_Ver_2/Shaders/SteeringIndicator.metal)，优先采用与现有 `RaceHUD.metal` 一致的解析图元思路：
  - 弧带：可用 ring segment / arc band 的距离场或等价解析表达
  - 小三角：可用三角形距离场或小型显式三角 primitive
- 第一版不追求抽象复用 `RaceHUDMetalPipeline`，先确保独立 renderer 边界清晰；待以后出现更多驾驶仪表 HUD，再考虑抽公共 2D primitive helper。

计划依据：当前 overlay renderers 都通过 [GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift) 挂到 [GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift)，因此新指示器应继续遵守 `MetalComposableRenderer` 协议，而不是自己拿 drawable。

## 阶段 4：接入 iOS overlay 装配与绘制层级

- 在 [GameEngine_Ver_2/Platform/iOS/iOSViewController.swift](GameEngine_Ver_2/Platform/iOS/iOSViewController.swift) 中新增 `steeringIndicatorMetalRenderer` lazy 属性。
- 将其并入 `combinedMetalOverlayRenderers`，层级顺序固定为：
  - `VirtualControlsMetalRenderer`
  - `SteeringIndicatorMetalRenderer`
  - `RaceHUDMetalRenderer`
- 保持 `runtime.addFrameRenderer(...)` 的注册顺序与 overlay 数组一致，并继续让 [GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift](GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift) 作为唯一 present 入口。
- 当前阶段以 iOS Metal 路径为正式交付目标；macOS 先保持 compile-clean，不强行装配 steering overlay。

这样安排的原因是：方向弧属于 gameplay feedback，不应被虚拟控件挡住；同时它又低于 lap/time/restart HUD，避免后续 HUD 文本或按钮被方向弧压住。

## 阶段 5：回归验证与边界复核

- 构建验证：
  - iOS Simulator Debug build 通过
  - macOS Debug build 继续 compile-clean
  - 新增 `.metal` 文件与 `.swift` 文件都被 target 正确编入
- 布局验证：
  - `splitVertical` 下方向弧出现在 3D gameplay 区域下方中间，而不是跑到虚拟控件区域
  - 无 `.gameplay` viewport 的路径能正确回退到 `mainViewport`
  - 在不同安全区/屏幕尺寸下，方向弧不会被 Home indicator 或底部边缘裁掉
- 行为验证：
  - `steeringInput = 0` 时小三角位于弧中央
  - `steeringInput < 0` 时向左移动
  - `steeringInput > 0` 时向右移动
  - 赛车 `finished` 状态下是否继续显示由计划默认维持可见，若产品后续要改，可只调整 assembler 的可见性逻辑
- 边界检查：
  - overlay 不参与 hit-test，不影响 `RaceHUDInputSystem` 和 `VirtualControlsSystem`
  - 深度状态和 alpha blending 不破坏现有 scene / HUD / virtual controls 的渲染顺序

## 交付边界

- 第一版不处理拖拽、点击、主题换肤、动画惯性、发光特效。
- 第一版不把 `steeringInput` 切换成 `frontWheelSteeringRadians`；若后续要表现“实际打角”，只需替换 assembler 的数据来源和归一化规则。
- 第一版不强推跨平台 HUD 装配统一；iOS 为正式验证目标，macOS 先保持编译通过。
