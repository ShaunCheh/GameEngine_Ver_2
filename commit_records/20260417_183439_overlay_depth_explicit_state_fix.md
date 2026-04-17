# 20260417_183439_overlay_depth_explicit_state_fix

## 记录范围

- 本文件如实记录 `@.cursor/plans/overlay_depth_修复_3240bc9c.plan.md` 实施后，本轮工作区里实际保留下来的代码改动与验证结果。
- 文件名前缀时间戳 `20260417_183439` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码与 `xcodebuild` 构建输出，但没有直接粘贴原始 `git diff`。
- 生成本记录前，与本任务直接相关的当前 changes 包含 1 个计划文件和 2 个代码文件；其中真正的运行时代码修复只落在 `GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift` 与 `GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift`。
- 本轮修复的根因不是“iOS 单点兼容问题”，而是当前主 pass 已经是 depth-backed，但 overlay / triangle fallback 仍通过 `setDepthStencilState(nil)` 表达“不参与深度”，这与现有 pass 合同冲突，也会在 iOS Metal validation 下触发 `depthStencilState must not be nil`。

## 当前改动概览

```bash
# 文件路径: 本轮任务相关文件状态（生成本记录前）
# 函数/命令: git status --short -- ".cursor/plans/overlay_depth_修复_3240bc9c.plan.md" "GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift"
# 功能说明: 下面是生成本记录前，与本轮 overlay depth 修复直接相关的当前 changes。
 M .cursor/plans/overlay_depth_修复_3240bc9c.plan.md
 M GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
```

```bash
# 文件路径: 已跟踪代码文件差异统计（overlay depth 修复相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift"
# 功能说明: 下面是本轮实际保留下来的代码文件增量统计；计划文件不计入运行时代码差异统计。
 .../Runtime/Rendering/Metal/TrianglePipeline.swift     | 18 +++++++++++++++---
 .../Rendering/Metal/VirtualControlsMetalPipeline.swift | 18 +++++++++++++++---
 2 files changed, 30 insertions(+), 6 deletions(-)
```

## 1. `VirtualControlsMetalPipeline.swift`：给 overlay 显式绑定“不写深度”的合法 state

当前架构里，`VirtualControlsMetalPipeline` 并不是单独开一个 overlay pass，而是跟 mesh scene 一起复用 `CombinedMetalFrameDrawer` 的同一个 depth-backed main pass。也正因为如此，继续在 `encode(...)` 里写 `encoder.setDepthStencilState(nil)`，就不再是“简单地禁用深度”，而是在已有 depth attachment 的 pass 里留下一个不合法的 encoder 状态。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: init?(device:) / func encode(...)
// 修改前功能: pipeline 只初始化 shader function，不持有自己的 depth state；encode 阶段直接用 `setDepthStencilState(nil)` 表达“虚拟控件不参与深度”，在 depth-backed main pass 下会触发 Metal validation。
final class VirtualControlsMetalPipeline {
    private let device: MTLDevice
    private let circleVertexFunction: MTLFunction
    private let circleFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let circleVertexFunction = library.makeFunction(name: ShaderFunctionName.circleVertex),
              let circleFragmentFunction = library.makeFunction(name: ShaderFunctionName.circleFragment),
              let glyphVertexFunction = library.makeFunction(name: ShaderFunctionName.glyphVertex),
              let glyphFragmentFunction = library.makeFunction(name: ShaderFunctionName.glyphFragment) else {
            assertionFailure("VirtualControlsMetalPipeline requires VirtualControls.metal to be compiled into the default Metal library")
            return nil
        }

        self.device = device
        self.circleVertexFunction = circleVertexFunction
        self.circleFragmentFunction = circleFragmentFunction
        self.glyphVertexFunction = glyphVertexFunction
        self.glyphFragmentFunction = glyphFragmentFunction
    }

    func encode(...) {
        // ... 前置 guard 和 viewport / scissor 计算逻辑保持不变 ...
        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        encoder.setDepthStencilState(nil)

        // ... circle / glyph draw 继续复用同一个 encoder ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/VirtualControlsMetalPipeline.swift
// 函数/作用域: init?(device:) / func encode(...) / private static func makeOverlayDepthStencilState(device:)
// 修改后功能: pipeline 自己持有一个 `.always + isDepthWriteEnabled = false` 的 overlay depth state，在共享 depth-backed main pass 中显式声明“永远通过但不写深度”，既满足 Metal 校验，也不会污染 scene depth。
final class VirtualControlsMetalPipeline {
    private let device: MTLDevice
    private let circleVertexFunction: MTLFunction
    private let circleFragmentFunction: MTLFunction
    private let glyphVertexFunction: MTLFunction
    private let glyphFragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var circlePipelineStates: [UInt: MTLRenderPipelineState] = [:]
    private var glyphPipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let circleVertexFunction = library.makeFunction(name: ShaderFunctionName.circleVertex),
              let circleFragmentFunction = library.makeFunction(name: ShaderFunctionName.circleFragment),
              let glyphVertexFunction = library.makeFunction(name: ShaderFunctionName.glyphVertex),
              let glyphFragmentFunction = library.makeFunction(name: ShaderFunctionName.glyphFragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("VirtualControlsMetalPipeline requires VirtualControls.metal and an overlay depth state to be available")
            return nil
        }

        self.device = device
        self.circleVertexFunction = circleVertexFunction
        self.circleFragmentFunction = circleFragmentFunction
        self.glyphVertexFunction = glyphVertexFunction
        self.glyphFragmentFunction = glyphFragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(...) {
        // ... 前置 guard 和 viewport / scissor 计算逻辑保持不变 ...
        encoder.setViewport(viewport)
        encoder.setScissorRect(scissorRect)
        // Keep the controls above the 3D scene without writing or testing depth.
        encoder.setDepthStencilState(overlayDepthStencilState)

        // ... circle / glyph draw 继续复用同一个 encoder ...
    }

    private static func makeOverlayDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "VirtualControlsMetalPipeline.OverlayDepth"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
    }
}
```

这一步收掉的是架构层面的根因：overlay 是否参与深度，不再靠 `nil` 这种隐式状态表达，而是由 pipeline 自己明确声明。

## 2. `TrianglePipeline.swift`：让 triangle fallback 走同一套显式 depth 语义

这次不能只修虚拟控件，因为 `SceneMetalRenderer` 在没有 mesh scene 时仍可能走 `TrianglePipeline` fallback，而这条路径和 virtual controls 一样共享同一个 `depthStencilPixelFormat` 与主 pass。如果只改 active crash 点，不改 triangle fallback，就只是把表面症状从一条路径挪到另一条路径。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: init?(device:) / func encode(...)
// 修改前功能: triangle fallback 没有自己的 depth state，encode 阶段通过 `setDepthStencilState(nil)` 避免继承前序 mesh draw 的 depth 配置，但这种写法仍然依赖隐式状态。
final class TrianglePipeline {
    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private var pipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment) else {
            assertionFailure("TrianglePipeline requires Triangle.metal to be compiled into the default Metal library")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
    }

    func encode(...) {
        // ... pipelineState / uniforms 计算保持不变 ...
        encoder.setRenderPipelineState(pipelineState)
        encoder.setDepthStencilState(nil)

        // ... 三角形顶点和 uniform 编码保持不变 ...
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/TrianglePipeline.swift
// 函数/作用域: init?(device:) / func encode(...) / private static func makeOverlayDepthStencilState(device:)
// 修改后功能: triangle fallback 和 virtual controls 一样显式绑定 `.always + isDepthWriteEnabled = false`，从而在共享 depth-backed main pass 时明确表达“可绘制但不读写深度”。
final class TrianglePipeline {
    private let device: MTLDevice
    private let vertexFunction: MTLFunction
    private let fragmentFunction: MTLFunction
    private let overlayDepthStencilState: MTLDepthStencilState
    private var pipelineStates: [UInt: MTLRenderPipelineState] = [:]

    init?(device: MTLDevice) {
        guard let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: ShaderFunctionName.vertex),
              let fragmentFunction = library.makeFunction(name: ShaderFunctionName.fragment),
              let overlayDepthStencilState = Self.makeOverlayDepthStencilState(device: device) else {
            assertionFailure("TrianglePipeline requires Triangle.metal and an overlay depth state to be available")
            return nil
        }

        self.device = device
        self.vertexFunction = vertexFunction
        self.fragmentFunction = fragmentFunction
        self.overlayDepthStencilState = overlayDepthStencilState
    }

    func encode(...) {
        // ... pipelineState / uniforms 计算保持不变 ...
        encoder.setRenderPipelineState(pipelineState)
        // Keep the 2D fallback isolated from scene depth while sharing the pass.
        encoder.setDepthStencilState(overlayDepthStencilState)

        // ... 三角形顶点和 uniform 编码保持不变 ...
    }

    private static func makeOverlayDepthStencilState(device: MTLDevice) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "TrianglePipeline.OverlayDepth"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: descriptor)
    }
}
```

这一步把 mesh / triangle / virtual controls 三条 pipeline 的 depth 语义统一到了“各自显式持有自己的 depth state”这一条架构原则上，后续如果要补 HUD、debug draw 或真正参与 depth 的 overlay，也有了稳定的扩展方式。

## 验证结果

```bash
# 文件路径: iOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 下面摘录的是本轮 overlay depth 修复后的 iOS 构建结果摘要。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: macOS Debug 构建输出摘要
# 函数/命令: xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=macOS" CODE_SIGNING_ALLOWED=NO build
# 功能说明: 下面摘录的是本轮共享 Metal pipeline 改动后的 macOS 构建结果摘要，用于确认跨平台路径没有被带坏。
** BUILD SUCCEEDED **
```

## 本轮结论

- `VirtualControlsMetalPipeline` 的活跃崩溃点已经从 `nil depthStencilState` 改为显式合法的 overlay depth state。
- `TrianglePipeline` 的 latent 同类问题也一并收掉，避免只修当前 iOS 路径而把隐患留在 fallback 路径。
- `CombinedMetalFrameDrawer`、`SceneMetalRenderer`、平台装配层和现有单主 pass / 单 `present` 架构没有被改动；本轮只修 depth 语义表达方式，不另开新 pass，不改 engine-renderer 边界。
