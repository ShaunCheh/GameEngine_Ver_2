---
name: Overlay Depth 修复
overview: 在不改动单主 pass / 单 present 架构的前提下，修复 iOS 上 `setDepthStencilState(nil)` 触发的 Metal validation 崩溃，并把 overlay / triangle fallback 的 depth 语义收敛为显式状态。计划同时覆盖当前活跃的虚拟摇杆路径和潜在的 triangle fallback 路径，避免只补表层症状。
todos:
  - id: overlay-depth-state
    content: 为 VirtualControlsMetalPipeline 设计并接入显式的 no-depth-write overlay state，替换 nil depthStencilState
    status: completed
  - id: triangle-depth-state
    content: 让 TrianglePipeline 采用相同的显式 depth-state 合同，补齐 triangle fallback 的同类隐患
    status: completed
  - id: depth-regression-verify
    content: 针对 iOS 当前路径、triangle fallback 与 macOS 共享路径制定并执行回归验证
    status: completed
isProject: false
---

# 修复 iOS Overlay Depth State

## 目标

在保留现有 `CombinedMetalFrameDrawer` 单主 pass、单 `present`、engine-renderer 解耦架构的前提下，修复 iOS 上因 `setDepthStencilState(nil)` 触发的 Metal validation 崩溃，并把 overlay / triangle fallback 的 depth 行为改成显式、可扩展的 pipeline 级语义。

## 架构锚点

- [iOSGameView.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Platform/iOS/iOSGameView.swift) 在宿主 `MTKView` 上固定开启 `depthStencilPixelFormat = .depth32Float`，说明当前 onscreen surface 本来就是 depth-backed。
- [CombinedMetalFrameDrawer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift) 的 `configureDepthAttachment(...)` 会给主 pass 挂 depth texture，并通过 [MetalCompositionContracts.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/MetalCompositionContracts.swift) 的 `CombinedMetalFrameEnvelope.depthStencilPixelFormat` 把同一套 pass 合同传给 scene 和 overlay。
- [MeshPipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift) 已经是正确范式：pipeline 自持显式 `MTLDepthStencilState`，`encode(...)` 中明确绑定自己的 depth 语义。
- [VirtualControlsMetalPipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift) 和 [TrianglePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift) 当前都在 `encode(...)` 中调用 `encoder.setDepthStencilState(nil)`，但对应的 render pipeline state 又绑定了 `depthAttachmentPixelFormat`；这正是当前 iOS 崩溃的根因。

```mermaid
flowchart LR
    iOSGameView["iOSGameView"]
    frameDrawer["CombinedMetalFrameDrawer"]
    sceneRenderer["SceneMetalRenderer"]
    meshPipeline["MeshPipeline"]
    trianglePipeline["TrianglePipeline"]
    overlayRenderer["VirtualControlsMetalRenderer"]
    overlayPipeline["VirtualControlsMetalPipeline"]

    iOSGameView --> frameDrawer
    frameDrawer -->|"主场景编码"| sceneRenderer
    sceneRenderer --> meshPipeline
    sceneRenderer -->|"triangle fallback"| trianglePipeline
    frameDrawer -->|"Overlay编码"| overlayRenderer
    overlayRenderer --> overlayPipeline
```



## 实施步骤

1. 在 [VirtualControlsMetalPipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift) 中引入 pipeline 自持的 overlay depth state。
  - 增加私有 `MTLDepthStencilState` 属性，并在 `init?(device:)` 中创建。
  - depth 语义使用 `depthCompareFunction = .always`、`isDepthWriteEnabled = false`，明确表达“可以在 depth-backed pass 中绘制，但不参与深度写入，也不受前序 mesh depth state 污染”。
  - 在 `encode(...)` 中用该显式 state 替换 `encoder.setDepthStencilState(nil)`，其余 circle / glyph 编码逻辑、blending、viewport / scissor 不动。
2. 在 [TrianglePipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift) 中采用同样的显式 depth-state 策略。
  - 保持与 `MeshPipeline` 一样的“pipeline 自己持有自己的 depth 语义”风格，而不是把这类状态判断上推到 drawer 或 renderer。
  - 这样既能修掉当前活跃的 virtual controls 崩溃，也能补上 `SceneMetalRenderer` triangle fallback 在同一 depth-backed pass 下的同类隐患。
3. 保持 render-pass 架构不变，不在错误层级打补丁。
  - 不修改 [CombinedMetalFrameDrawer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/CombinedMetalFrameDrawer.swift)、[VirtualControlsMetalRenderer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalRenderer.swift)、[SceneMetalRenderer.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift) 的职责边界。
  - 继续由 host / drawer 决定 pass 是否带 depth；具体 draw 是否读写 depth 由各 pipeline 明确声明。这样修的是“depth 语义表达方式”这个根因，而不是临时规避某个 iOS 断言。
4. 按共享代码路径做回归验证。
  - iOS：开启 Metal validation 运行当前 `CarPreviewEngine + VirtualControls` 路径，确认不再触发 `depthStencilState must not be nil`，且摇杆 / 按钮仍正常叠加显示。
  - 场景深度：确认车模仍使用 [MeshPipeline.swift](/Users/shaun/Library/Mobile Documents/com~~apple~~CloudDocs/Develop/GameEngine_Ver_2/GameEngine_Ver_2/Runtime/Rendering/Metal/MeshPipeline.swift) 的 depth test / write，前后遮挡关系不被 overlay 修复影响。
  - Triangle fallback：如果当前 app 装配路径默认打不到 triangle demo，则补一次针对 fallback 的定向验证，确保 `TrianglePipeline` 在同一 depth-backed pass 下也不再依赖 `nil` state。
  - macOS：做一次最小烟测，因为这次改的是共享 Metal pipeline 代码，不应只在 iOS 视角下放过跨平台回归。

## 结果边界

- 本次不新增第二个 render pass，不改变 `CombinedMetalFrameEnvelope` 结构，不动 engine / runtime / asset pipeline。
- 本次不会阻碍后续 HUD、debug overlay、depth-aware UI 扩展；相反，后续若需要“参与 depth 的 overlay”，可以在各 pipeline 上新增第二种显式 `MTLDepthStencilState`，而不是重新回到 `nil` 的隐式做法。

