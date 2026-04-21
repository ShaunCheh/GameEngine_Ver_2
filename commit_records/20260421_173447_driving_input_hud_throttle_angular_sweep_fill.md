# 20260421_173447_driving_input_hud_throttle_angular_sweep_fill

## 记录范围

- 本文件如实记录本轮“油门指示器改为沿弧线扫角填充，并引入枚举切换”的实际源码改动与验证结果。
- 文件名前缀时间戳 `20260421_173447` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮 `git status --short`、逐文件 `git diff`、当前源码、`ReadLints` 与 `xcodebuild` 构建结果，但没有直接粘贴原始 `git diff`。
- 生成本记录前，本轮实际源码改动集中在 `2` 个文件：
  - `GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift`
  - `GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift`
- 本轮没有修改任何既有计划 `.md` 文件，也没有提交代码。

## 当前改动概览

```bash
# 文件路径: 项目根目录（生成本记录前的工作区状态）
# 函数/命令: git status --short
# 功能说明: 如实记录生成本 markdown 之前，这一轮“扫角填充”源码改动在工作区里的真实状态。
 M GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
```

从当前 changes 看，这一轮不是继续扩 HUD 组件数量，而是把油门前景扇区的填充事实源从“半径增长”改成“角度增长”，并把选择逻辑从写死实现提升成可切换枚举。

本轮刻意不做的是：

- 不修改 `GameEngine_Ver_2/Shaders/DrivingInputHUD.metal`
- 不修改 `GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalRenderer.swift`
- 不修改 `GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`
- 不修改 steering 弧带与红色游标的绘制逻辑

## 1. `DrivingInputHUDLayout.swift`：把油门填充从“写死径向扩张”提升为“枚举可切换，默认扫角”

这次修改的根因在布局层。修改前，油门前景扇区的模式语义仍然停留在 `fillDirection`，而且只有 `.radialOutward` 一种实现，导致 `throttleFillRatio` 只能驱动外半径变大，不能驱动扇区沿弧线增长。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
// 函数/作用域: DrivingInputHUDThrottleSectorSemantics / DrivingInputHUDResolvedLayout / DrivingInputHUDLayoutResolver.resolve(...)
// 修改前功能: 油门前景扇区只有“径向向外扩张”一种填充方式，默认值也固定为径向模式。
enum DrivingInputHUDThrottleFillDirection: Equatable {
    case radialOutward
}

struct DrivingInputHUDThrottleSectorSemantics: Equatable {
    var placement: DrivingInputHUDThrottleSectorPlacement = .insideSharedArc
    var fillDirection: DrivingInputHUDThrottleFillDirection = .radialOutward
    var showsBackgroundSector: Bool = true
    // ... 省略未改动字段 ...
}

struct DrivingInputHUDResolvedLayout: Equatable {
    // ... 省略未改动字段 ...
    var throttleFillRatio: CGFloat
    var throttleFillDirection: DrivingInputHUDThrottleFillDirection
    var showsThrottleBackgroundSector: Bool

    var throttleFilledInnerRadius: CGFloat {
        switch throttleFillDirection {
        case .radialOutward:
            throttleSectorInnerRadius
        }
    }

    var throttleFilledOuterRadius: CGFloat {
        switch throttleFillDirection {
        case .radialOutward:
            throttleSectorInnerRadius + (throttleSectorThickness * throttleFillRatio)
        }
    }
}

return DrivingInputHUDResolvedLayout(
    // ... 省略未改动参数 ...
    throttleFillRatio: throttleInput,
    throttleFillDirection: Self.semantics.throttleSector.fillDirection,
    showsThrottleBackgroundSector: Self.semantics.throttleSector.showsBackgroundSector
)
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift
// 函数/作用域: DrivingInputHUDThrottleSectorSemantics / DrivingInputHUDResolvedLayout / DrivingInputHUDLayoutResolver.resolve(...)
// 修改后功能: 把油门填充语义提升为 fillMode 枚举，并把默认模式切到 angularSweep；布局层同时解出前景扇区专用的起止角，供 GPU 直接消费。
enum DrivingInputHUDThrottleFillMode: Equatable {
    case angularSweep
    case radialOutward
}

struct DrivingInputHUDThrottleSectorSemantics: Equatable {
    var placement: DrivingInputHUDThrottleSectorPlacement = .insideSharedArc
    var fillMode: DrivingInputHUDThrottleFillMode = .angularSweep
    var showsBackgroundSector: Bool = true
    // ... 省略未改动字段 ...
}

struct DrivingInputHUDResolvedLayout: Equatable {
    // ... 省略未改动字段 ...
    var throttleFillRatio: CGFloat
    var throttleFillMode: DrivingInputHUDThrottleFillMode
    var showsThrottleBackgroundSector: Bool

    var throttleSectorSweepRadians: CGFloat {
        sharedArcGeometry.sweepRadians
    }

    var throttleFilledInnerRadius: CGFloat {
        switch throttleFillMode {
        case .angularSweep, .radialOutward:
            throttleSectorInnerRadius
        }
    }

    var throttleFilledOuterRadius: CGFloat {
        switch throttleFillMode {
        case .angularSweep:
            throttleSectorOuterRadius
        case .radialOutward:
            throttleSectorInnerRadius + (throttleSectorThickness * throttleFillRatio)
        }
    }

    var throttleFilledStartAngleRadians: CGFloat {
        switch throttleFillMode {
        case .angularSweep, .radialOutward:
            throttleSectorStartAngleRadians
        }
    }

    var throttleFilledEndAngleRadians: CGFloat {
        switch throttleFillMode {
        case .angularSweep:
            throttleSectorStartAngleRadians + (throttleSectorSweepRadians * throttleFillRatio)
        case .radialOutward:
            throttleSectorEndAngleRadians
        }
    }

    var showsThrottleFillSector: Bool {
        throttleFillRatio > 0.001
    }
}

return DrivingInputHUDResolvedLayout(
    // ... 省略未改动参数 ...
    throttleFillRatio: throttleInput,
    throttleFillMode: Self.semantics.throttleSector.fillMode,
    showsThrottleBackgroundSector: Self.semantics.throttleSector.showsBackgroundSector
)
```

这意味着布局层现在同时支持两种填充策略：

- `angularSweep`：保持扇区内外半径不变，只让前景扇区的结束角按 `throttleFillRatio` 沿弧线推进
- `radialOutward`：保留旧行为，让前景扇区的外半径按 `throttleFillRatio` 向外增长

而默认行为已经改成 `angularSweep`，因此当前工作区里真实生效的是“沿弧线扫角填充”。

## 2. `DrivingInputHUDMetalPipeline.swift`：前景扇区改为消费“已解析的填充角度”，并在零输入时跳过绘制

布局层改完之后，真正驱动 GPU 的入口是 `encodeThrottleFillSector(...)`。修改前，这里始终使用完整背景扇区的起止角，只是把内外半径换成“填充半径”，因此前景扇区只能表现为径向扩张。

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
// 函数/作用域: DrivingInputHUDMetalPipeline.encodeThrottleFillSector(...)
// 修改前功能: 前景油门扇区直接复用完整扇区的起止角，仅靠半径变化表现填充，因此只能显示径向扩张。
private func encodeThrottleFillSector(
    layout: DrivingInputHUDResolvedLayout,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard let uniforms = sectorUniforms(
        center: layout.arcCenter,
        innerRadius: layout.throttleFilledInnerRadius,
        outerRadius: layout.throttleFilledOuterRadius,
        startAngleRadians: layout.throttleSectorStartAngleRadians,
        endAngleRadians: layout.throttleSectorEndAngleRadians,
        fillColor: rgba(
            1.0,
            0.72,
            0.24,
            Float(Self.semantics.throttleSector.foregroundAlpha)
        ),
        presentation: presentation
    ) else {
        return
    }

    encodeSector(
        uniforms: uniforms,
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat,
        into: encoder
    )
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift
// 函数/作用域: DrivingInputHUDMetalPipeline.encodeThrottleFillSector(...)
// 修改后功能: 前景油门扇区改为消费布局层解出的填充起止角；当油门接近 0 时直接跳过绘制，避免出现零宽度残影。
private func encodeThrottleFillSector(
    layout: DrivingInputHUDResolvedLayout,
    presentation: PresentationState,
    colorPixelFormat: MTLPixelFormat,
    depthStencilPixelFormat: MTLPixelFormat,
    into encoder: MTLRenderCommandEncoder
) {
    guard layout.showsThrottleFillSector,
          let uniforms = sectorUniforms(
        center: layout.arcCenter,
        innerRadius: layout.throttleFilledInnerRadius,
        outerRadius: layout.throttleFilledOuterRadius,
        startAngleRadians: layout.throttleFilledStartAngleRadians,
        endAngleRadians: layout.throttleFilledEndAngleRadians,
        fillColor: rgba(
            1.0,
            0.72,
            0.24,
            Float(Self.semantics.throttleSector.foregroundAlpha)
        ),
        presentation: presentation
    ) else {
        return
    }

    encodeSector(
        uniforms: uniforms,
        colorPixelFormat: colorPixelFormat,
        depthStencilPixelFormat: depthStencilPixelFormat,
        into: encoder
    )
}
```

这一改动的直接结果是：shader 侧继续沿用原有的扇区裁剪能力，但 CPU 传入的前景扇区 `startAngleRadians` / `endAngleRadians` 已经不再等于完整背景扇区范围，而是等于“根据油门比例解出来的真实扫角范围”。

## 3. 本轮未改动但需要说明的部分

本轮没有修改 `GameEngine_Ver_2/Shaders/DrivingInputHUD.metal`。原因不是遗漏，而是当前 shader 本身已经支持按 `innerRadius` / `outerRadius` / `startAngleRadians` / `endAngleRadians` 解析任意扇区，所以这次只需要把 CPU 侧传给 shader 的前景扇区参数改正确即可。

## 4. 验证结果

```bash
# 文件路径: 项目根目录（本轮扫角填充回归验证）
# 函数/命令: ReadLints / xcodebuild
# 功能说明: 验证 fillMode 默认切到 angularSweep 后，没有引入静态检查错误或平台构建回归。
ReadLints:
- GameEngine_Ver_2/Runtime/Rendering/DrivingInputHUDLayout.swift -> 无新增错误
- GameEngine_Ver_2/Runtime/Rendering/Metal/DrivingInputHUDMetalPipeline.swift -> 无新增错误

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=iOS Simulator,id=044D7F0E-9188-4A5F-8585-FA072F2FF30F" build
# 结果: BUILD SUCCEEDED

xcodebuild -project "GameEngine_Ver_2.xcodeproj" -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 结果: BUILD SUCCEEDED
```

## 结论

这次记录对应的真实源码状态可以概括为：

- 油门前景扇区的填充模式从“单一径向扩张”升级为“枚举可切换”
- 默认模式已切到 `angularSweep`
- GPU 侧现在消费的是布局层解出的“前景扇区真实扫角范围”
- 当前工作区中与这次需求直接相关的源码修改只有 `2` 个文件，且均已通过 lint 与双平台 Debug 构建验证
