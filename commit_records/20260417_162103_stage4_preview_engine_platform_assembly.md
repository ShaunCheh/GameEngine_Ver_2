# 20260417_162103_stage4_preview_engine_platform_assembly

## 记录范围

- 本文件如实记录 `@.cursor/plans/赛车模型展示_78d0a34c.plan.md` 的“阶段 4：把平台装配切到车模预览引擎”实施后，本轮工作区里的实际代码改动。
- 文件名前缀时间戳 `20260417_162103` 来自系统命令 `date +"%Y%m%d_%H%M%S"` 的实际输出。
- 记录内容参考了本轮相关路径的 `git status --short -- ...`、`git diff -- ...`、`git diff --stat -- ...`、当前源码，以及本轮 lint / 构建验证结果，但没有直接粘贴原始 `git diff`。
- 当前工作区里仍存在阶段 3 以及更早阶段的未提交 changes；为避免不同阶段混在一起，本记录只覆盖这次阶段 4 直接改到的 4 个文件：`GameEngine_Ver_2/Platform/macOS/macOSViewController.swift`、`GameEngine_Ver_2/Platform/iOS/iOSViewController.swift`、`GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift`、`GameEngine_Ver_2/Engine/CarPreviewEngine.swift`。
- 本阶段完成的是“平台装配正式切到 `CarPreviewEngine` + 共享 `MeshAssetCatalog` 预检结果 + 补装配失败日志”。本阶段没有再改 mesh pipeline / depth 路径本身，也没有进入阶段 5 的手动运行回归。

## 当前改动概览

```bash
# 文件路径: 工作区状态（仅阶段 4 相关路径）
# 函数/命令: git status --short -- "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift" "GameEngine_Ver_2/Engine/CarPreviewEngine.swift"
# 功能说明: 下面是生成本记录前，与阶段 4 直接相关的当前 changes。
 M GameEngine_Ver_2/Engine/CarPreviewEngine.swift
 M GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
 M GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
 M GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
```

```bash
# 文件路径: 已跟踪文件差异统计（仅阶段 4 相关路径）
# 函数/命令: git diff --stat -- "GameEngine_Ver_2/Platform/macOS/macOSViewController.swift" "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift" "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift" "GameEngine_Ver_2/Engine/CarPreviewEngine.swift"
# 功能说明: 下面是本轮阶段 4 代码改动的文件级增量统计。
 GameEngine_Ver_2/Engine/CarPreviewEngine.swift     |  22 +++--
 .../Platform/iOS/iOSViewController.swift           | 100 +++++++++++++++++----
 .../Platform/macOS/macOSViewController.swift       |  91 ++++++++++++++++---
 .../Rendering/Metal/SceneMetalRenderer.swift       |   6 +-
 4 files changed, 182 insertions(+), 37 deletions(-)
```

## 1. `macOSViewController.swift`：macOS 单视口装配切到 `CarPreviewEngine`

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性定义区 / loadView()
// 修改前功能: macOS 装配层仍然直接实例化 `TriangleDemoEngine()`，并由 ViewController 内部静默创建 `SceneMetalRenderer(device:)`。
@MainActor
final class macOSViewController: NSViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .singleFullSurface
    )
    private lazy var gameView = macOSGameView(runtime: runtime)
    private lazy var sceneMetalRenderer = gameView.metalDevice.flatMap { device in
        SceneMetalRenderer(device: device)
    }
    private lazy var combinedMetalFrameDrawer = sceneMetalRenderer.flatMap { sceneMetalRenderer in
        CombinedMetalFrameDrawer(
            deviceProvider: gameView,
            drawScheduler: gameView,
            sceneRenderer: sceneMetalRenderer
        )
    }

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        }
        frameDriver.attach(to: gameView)
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/macOS/macOSViewController.swift
// 函数/作用域: 属性定义区 / loadView() / makePreviewAssetCatalogResult() / makeEngineCore() / makeSceneMetalRenderer()
// 修改后功能: macOS 优先切到 `CarPreviewEngine`，先在装配层预检 `MeshAssetCatalog + low_poly_car_1`，再把同一份结果同时传给 engine 与 renderer，并补装配失败日志。
@MainActor
final class macOSViewController: NSViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1

    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makePreviewAssetCatalogResult()
    private lazy var engineCore = makeEngineCore()
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .singleFullSurface
    )
    private lazy var gameView = macOSGameView(runtime: runtime)
    private lazy var sceneMetalRenderer = makeSceneMetalRenderer()
    private lazy var combinedMetalFrameDrawer = makeCombinedMetalFrameDrawer()

    override func loadView() {
        view = gameView
        runtime.attachRenderSurfaceProvider(gameView)
        // ViewController only assembles engine + runtime + renderer + host view.
        // Future racing rules, asset lifetime, and scene internals still stay
        // below this layer instead of flowing back into platform controllers.
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        } else {
            NSLog(
                "[macOSViewController] kind=metalAssemblyIncomplete sceneRendererReady=%@ combinedDrawerReady=%@",
                String(sceneMetalRenderer != nil),
                String(combinedMetalFrameDrawer != nil)
            )
        }
        frameDriver.attach(to: gameView)
    }

    private func makeEngineCore() -> CarPreviewEngine {
        CarPreviewEngine(assetCatalog: resolvedMeshAssetCatalog())
    }

    private func makePreviewAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
        do {
            let assetCatalog = try MeshAssetCatalog()
            _ = try assetCatalog.loadAsset(id: Self.previewAssetID.rawValue)
            return .success(assetCatalog)
        } catch {
            NSLog(
                "[macOSViewController] kind=previewAssetCatalogFailed assetID=%@ bundle=%@ error=%@",
                Self.previewAssetID.rawValue,
                Bundle.main.bundleURL.path,
                String(describing: error)
            )
            return .failure(error)
        }
    }

    private func makeSceneMetalRenderer() -> SceneMetalRenderer? {
        guard let device = gameView.metalDevice else {
            NSLog("[macOSViewController] kind=missingMetalDevice")
            return nil
        }

        guard let sceneMetalRenderer = SceneMetalRenderer(
            device: device,
            assetCatalogResult: meshAssetCatalogResult
        ) else {
            NSLog("[macOSViewController] kind=sceneMetalRendererInitFailed")
            return nil
        }

        return sceneMetalRenderer
    }
}
```

变更说明：

- 这一步完成了阶段 4 里“macOS 优先接通最终链路”的核心目标，真正把平台装配从 `TriangleDemoEngine` 切到了 `CarPreviewEngine`。
- 资源预检放在装配层，是为了让“缺失导入产物 / bundle 解析失败”在平台入口就有明确日志，而不是继续分散在 engine / renderer 内部静默回退。

## 2. `iOSViewController.swift`：iOS 复用同一预览引擎与 scene path，不另起一条车模链路

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性定义区 / loadView()
// 修改前功能: iOS 仍然使用 `TriangleDemoEngine()`，并在 controller 内部静默构造 `SceneMetalRenderer(device:)`；虚拟手柄链路和车模展示还没复用同一 preview engine。
final class iOSViewController: UIViewController {
    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .splitVertical(splitViewportConfiguration)
    )
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var sceneMetalRenderer = gameView.metalDevice.flatMap { device in
        SceneMetalRenderer(device: device)
    }
    ...
    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            switch virtualControlsRenderMode {
            case .metal:
                if let virtualControlsMetalRenderer {
                    runtime.addFrameRenderer(virtualControlsMetalRenderer)
                }
            case .uiView:
                if let virtualControlsRenderer {
                    runtime.addFrameRenderer(virtualControlsRenderer)
                }
            }
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        }
        installVirtualControlsOverlayIfNeeded()
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Platform/iOS/iOSViewController.swift
// 函数/作用域: 属性定义区 / loadView() / makePreviewAssetCatalogResult() / makeEngineCore() / makeSceneMetalRenderer()
// 修改后功能: iOS 改为复用与 macOS 相同的 `CarPreviewEngine + SceneMetalRenderer` 主链，同时保留现有虚拟手柄 metal / UIView 叠加路径，并补平台装配失败日志。
final class iOSViewController: UIViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1

    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makePreviewAssetCatalogResult()
    private lazy var engineCore = makeEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .splitVertical(splitViewportConfiguration)
    )
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var sceneMetalRenderer = makeSceneMetalRenderer()
    ...
    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        // ViewController only assembles engine + runtime + renderer + host view.
        // Virtual controls stay as platform composition details, while future
        // racing rules and scene-resource ownership remain below this layer.
        if let sceneMetalRenderer, let combinedMetalFrameDrawer {
            runtime.addFrameRenderer(sceneMetalRenderer)
            switch virtualControlsRenderMode {
            case .metal:
                if let virtualControlsMetalRenderer {
                    runtime.addFrameRenderer(virtualControlsMetalRenderer)
                }
            case .uiView:
                if let virtualControlsRenderer {
                    runtime.addFrameRenderer(virtualControlsRenderer)
                }
            }
            gameView.metalFrameDrawer = combinedMetalFrameDrawer
            runtime.addFrameRenderer(combinedMetalFrameDrawer)
        } else {
            NSLog(
                "[iOSViewController] kind=metalAssemblyIncomplete sceneRendererReady=%@ combinedDrawerReady=%@",
                String(sceneMetalRenderer != nil),
                String(combinedMetalFrameDrawer != nil)
            )
        }
        installVirtualControlsOverlayIfNeeded()
    }

    private func makeEngineCore() -> CarPreviewEngine {
        CarPreviewEngine(assetCatalog: resolvedMeshAssetCatalog())
    }

    private func makePreviewAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
        do {
            let assetCatalog = try MeshAssetCatalog()
            _ = try assetCatalog.loadAsset(id: Self.previewAssetID.rawValue)
            return .success(assetCatalog)
        } catch {
            NSLog(
                "[iOSViewController] kind=previewAssetCatalogFailed assetID=%@ bundle=%@ error=%@",
                Self.previewAssetID.rawValue,
                Bundle.main.bundleURL.path,
                String(describing: error)
            )
            return .failure(error)
        }
    }

    private func makeSceneMetalRenderer() -> SceneMetalRenderer? {
        guard let device = gameView.metalDevice else {
            NSLog("[iOSViewController] kind=missingMetalDevice")
            return nil
        }

        guard let sceneMetalRenderer = SceneMetalRenderer(
            device: device,
            assetCatalogResult: meshAssetCatalogResult
        ) else {
            NSLog("[iOSViewController] kind=sceneMetalRendererInitFailed")
            return nil
        }

        return sceneMetalRenderer
    }
}
```

变更说明：

- 这里没有把 iOS 搞成另一套“车模专用展示逻辑”，而是继续复用同一个 preview engine 和 scene renderer，只保留虚拟手柄的现有叠加方式。
- 这样阶段 4 完成后，macOS / iOS 已经站在同一条 scene pipeline 上，后面进入正式赛车玩法时不会分裂出两套车模主链。

## 3. `SceneMetalRenderer.swift`：资源入口从内部静默探测改为平台装配层显式注入

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: init?(device:)
// 修改前功能: renderer 自己在内部 `Result { try MeshAssetCatalog() }`，平台装配层无法统一控制资源预检结果，也无法在入口层打出明确日志。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let meshAssetStore: MeshAssetStore

    init?(device: MTLDevice) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        let assetCatalogResult: Result<MeshAssetCatalog, Error> = Result { try MeshAssetCatalog() }
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift
// 函数/作用域: init?(device:assetCatalogResult:)
// 修改后功能: renderer 改为接收平台装配层注入的 `MeshAssetCatalog` 预检结果，和 `CarPreviewEngine` 共享同一份资源入口判断。
final class SceneMetalRenderer: MetalComposableRenderer {
    private let trianglePipeline: TrianglePipeline
    private let meshPipeline: MeshPipeline
    private let meshAssetStore: MeshAssetStore

    init?(
        device: MTLDevice,
        assetCatalogResult: Result<MeshAssetCatalog, Error>
    ) {
        guard let trianglePipeline = TrianglePipeline(device: device),
              let meshPipeline = MeshPipeline(device: device) else {
            return nil
        }

        self.trianglePipeline = trianglePipeline
        self.meshPipeline = meshPipeline
        self.meshAssetStore = MeshAssetStore(
            device: device,
            assetCatalogResult: assetCatalogResult
        )
    }
}
```

变更说明：

- 这一步没有改 renderer 的 scene 编码行为，真正改变的是资源入口控制权：由平台装配层先预检，再把结果分发给 renderer。
- 这样能保证装配层、engine、renderer 对“资源是否可用”有同一份判断，而不是每层各自 `try?` 后悄悄回退。

## 4. `CarPreviewEngine.swift`：去掉内部静默创建 catalog，并在回退时明确记录错误

修改前：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: init(...) / private static func makePreviewRig(...)
// 修改前功能: engine 内部会 `assetCatalog ?? (try? MeshAssetCatalog())`，资源失败时直接静默走默认机位，没有明确日志。
init(
    clearColor: RenderClearColor = ...,
    carAssetID: RenderMeshAssetID = .lowPolyCar1,
    orbitAngularVelocityRadiansPerSecond: Float = .pi / 8,
    assetCatalog: MeshAssetCatalog? = nil
) {
    self.clearColor = clearColor
    self.carAssetID = carAssetID
    self.orbitAngularVelocityRadiansPerSecond = orbitAngularVelocityRadiansPerSecond

    let resolvedCatalog = assetCatalog ?? (try? MeshAssetCatalog())
    self.previewRig = Self.makePreviewRig(
        for: carAssetID,
        using: resolvedCatalog
    )
}

private static func makePreviewRig(
    for assetID: RenderMeshAssetID,
    using assetCatalog: MeshAssetCatalog?
) -> PreviewRig {
    guard let assetCatalog,
          let asset = try? assetCatalog.loadAsset(id: assetID.rawValue) else {
        return PreviewRig(
            target: RenderVector3(x: 0, y: 0.75, z: 0),
            orbitRadius: 6,
            orbitHeight: 2.6
        )
    }

    return makePreviewRig(from: asset.bounds)
}
```

修改后：

```swift
// 文件路径: GameEngine_Ver_2/Engine/CarPreviewEngine.swift
// 函数/作用域: init(...) / private static func makePreviewRig(...)
// 修改后功能: engine 只消费装配层传入的 catalog；如果资源存在但加载失败，则记录日志后再回退到默认 preview rig。
init(
    clearColor: RenderClearColor = ...,
    carAssetID: RenderMeshAssetID = .lowPolyCar1,
    orbitAngularVelocityRadiansPerSecond: Float = .pi / 8,
    assetCatalog: MeshAssetCatalog? = nil
) {
    self.clearColor = clearColor
    self.carAssetID = carAssetID
    self.orbitAngularVelocityRadiansPerSecond = orbitAngularVelocityRadiansPerSecond

    self.previewRig = Self.makePreviewRig(
        for: carAssetID,
        using: assetCatalog
    )
}

private static func makePreviewRig(
    for assetID: RenderMeshAssetID,
    using assetCatalog: MeshAssetCatalog?
) -> PreviewRig {
    guard let assetCatalog else {
        return PreviewRig(
            target: RenderVector3(x: 0, y: 0.75, z: 0),
            orbitRadius: 6,
            orbitHeight: 2.6
        )
    }

    do {
        let asset = try assetCatalog.loadAsset(id: assetID.rawValue)
        return makePreviewRig(from: asset.bounds)
    } catch {
        NSLog(
            "[CarPreviewEngine] kind=previewRigFallback assetID=%@ error=%@",
            assetID.rawValue,
            String(describing: error)
        )
        return PreviewRig(
            target: RenderVector3(x: 0, y: 0.75, z: 0),
            orbitRadius: 6,
            orbitHeight: 2.6
        )
    }
}
```

变更说明：

- 这一步让 `CarPreviewEngine` 不再偷偷自己去探测 bundle 资源，而是只使用装配层已经准备好的结果。
- 如果 asset catalog 存在但某个资产加载失败，现在会留下明确日志，避免“看起来只是机位默认了，但真实原因其实是资源坏了”这种静默问题。

## 5. 本轮没有发生的改动

- 本轮没有修改 `CombinedMetalFrameDrawer.swift`、`MeshPipeline.swift`、`MeshAssetStore.swift` 或 host view；阶段 3 的 mesh / depth 路径保持不变，阶段 4 只做平台装配接线。
- 本轮没有修改 `RenderFrameSnapshot.swift` 或 `TriangleDemoEngine.swift`；旧 demo engine 仍然保留在工程里，但平台主装配已经不再使用它。
- 本轮没有进入阶段 5 的运行时手动回归，因此“窗口 resize / focus lost / focus gained / 车模实际可见 / depth 正常”还没有在真实运行中逐项确认。

## 验证结论

```bash
# 文件路径: Lint 验证
# 函数/命令: ReadLints(paths: ["GameEngine_Ver_2/Platform/macOS/macOSViewController.swift", "GameEngine_Ver_2/Platform/iOS/iOSViewController.swift", "GameEngine_Ver_2/Runtime/Rendering/Metal/SceneMetalRenderer.swift", "GameEngine_Ver_2/Engine/CarPreviewEngine.swift"])
# 功能说明: 检查本轮阶段 4 修改文件是否引入新的 IDE 诊断。
No linter errors found.
```

```bash
# 文件路径: 构建验证（macOS）
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "platform=macOS" build
# 功能说明: 验证阶段 4 的 macOS 装配切换后，preview engine + scene path + combined drawer 仍可编译通过。
** BUILD SUCCEEDED **
```

```bash
# 文件路径: 构建验证（iOS）
# 函数/命令: xcodebuild -scheme "GameEngine_Ver_2" -configuration Debug -destination "generic/platform=iOS" build
# 功能说明: 验证 iOS 复用同一 preview-engine 和 scene path 后，包含虚拟手柄叠加路径在内的共享装配链仍可编译通过。
** BUILD SUCCEEDED **
```
