//
//  iOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import UIKit

/// iOS reuses the same runtime and Metal submission chain while also hosting
/// virtual controls. Stage 7 switches the default iOS assembly to the racing
/// engine while keeping preview helpers available so garage/preview paths do
/// not get deleted as the playable loop becomes the primary experience.
final class iOSViewController: UIViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1
    private static let racingAssetIDs: [RenderMeshAssetID] = [
        .lowPolyCar1,
        .stadiumOvalTrack
    ]

    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let virtualControlsInputMode: VirtualControlsInputMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makeRacingAssetCatalogResult()
    private lazy var engineCore: any EngineCore = makeEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private lazy var virtualControlsSystem: VirtualControlsSystem = {
        var configuration = VirtualControlsSystem.Configuration()
        configuration.inputMode = virtualControlsInputMode
        return VirtualControlsSystem(configuration: configuration)
    }()
    private let raceHUDInputSystem = RaceHUDInputSystem()
    private lazy var runtime = GameRuntime(
        engine: engineCore,
        frameDriver: frameDriver,
        viewportPolicy: .splitVertical(splitViewportConfiguration)
    )
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var sceneMetalRenderer = makeSceneMetalRenderer()
    private lazy var virtualControlsMetalRenderer: VirtualControlsMetalRenderer? = {
        guard virtualControlsRenderMode == .metal,
              let device = gameView.metalDevice else {
            return nil
        }

        return VirtualControlsMetalRenderer(device: device)
    }()
    private lazy var steeringIndicatorMetalRenderer: SteeringIndicatorMetalRenderer? = {
        guard let device = gameView.metalDevice else {
            return nil
        }

        return SteeringIndicatorMetalRenderer(device: device)
    }()
    private lazy var raceHUDMetalRenderer: RaceHUDMetalRenderer? = {
        guard let device = gameView.metalDevice else {
            return nil
        }

        return RaceHUDMetalRenderer(device: device)
    }()
    private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
        var renderers: [any MetalComposableRenderer] = []
        if let virtualControlsMetalRenderer {
            renderers.append(virtualControlsMetalRenderer)
        }
        if let steeringIndicatorMetalRenderer {
            renderers.append(steeringIndicatorMetalRenderer)
        }
        if let raceHUDMetalRenderer {
            renderers.append(raceHUDMetalRenderer)
        }
        return renderers
    }()
    private lazy var combinedMetalFrameDrawer: CombinedMetalFrameDrawer? = makeCombinedMetalFrameDrawer()
    private lazy var virtualControlsOverlayView: UIViewVirtualControlsOverlayView? = {
        guard virtualControlsRenderMode == .uiView else {
            return nil
        }

        return UIViewVirtualControlsOverlayView()
    }()
    private lazy var virtualControlsRenderer: UIViewVirtualControlsRenderer? = {
        guard let virtualControlsOverlayView else {
            return nil
        }

        return UIViewVirtualControlsRenderer(overlayView: virtualControlsOverlayView)
    }()

    init(
        virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal,
        virtualControlsInputMode: VirtualControlsInputMode = .sliders,
        splitViewportConfiguration: SplitVerticalViewportConfiguration = SplitVerticalViewportConfiguration()
    ) {
        self.virtualControlsRenderMode = virtualControlsRenderMode
        self.virtualControlsInputMode = virtualControlsInputMode
        self.splitViewportConfiguration = splitViewportConfiguration
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        runtime.addFrameInputConsumer(raceHUDInputSystem)
        runtime.addFrameRenderer(raceHUDInputSystem)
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
            if let steeringIndicatorMetalRenderer {
                runtime.addFrameRenderer(steeringIndicatorMetalRenderer)
            }
            if let raceHUDMetalRenderer {
                runtime.addFrameRenderer(raceHUDMetalRenderer)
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

    override func viewDidLoad() {
        super.viewDidLoad()
        installApplicationLifecycleObservers()
        runtime.start()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        frameDriver.attach(to: gameView)
        gameView.handleFocusGained()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        gameView.handleFocusLost()
        runtime.stop()
    }

    private func installApplicationLifecycleObservers() {
        let notificationCenter = NotificationCenter.default
        notificationCenter.addObserver(
            self,
            selector: #selector(applicationWillResignActive(_:)),
            name: UIApplication.willResignActiveNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive(_:)),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
    }

    @objc
    private func applicationWillResignActive(_ notification: Notification) {
        guard isViewLoaded, view.window != nil else { return }
        gameView.handleFocusLost()
    }

    @objc
    private func applicationDidBecomeActive(_ notification: Notification) {
        guard isViewLoaded, view.window != nil else { return }
        gameView.handleFocusGained()
    }

    private func installVirtualControlsOverlayIfNeeded() {
        guard let virtualControlsOverlayView else {
            return
        }

        virtualControlsOverlayView.translatesAutoresizingMaskIntoConstraints = false
        gameView.addSubview(virtualControlsOverlayView)
        NSLayoutConstraint.activate([
            virtualControlsOverlayView.leadingAnchor.constraint(equalTo: gameView.leadingAnchor),
            virtualControlsOverlayView.trailingAnchor.constraint(equalTo: gameView.trailingAnchor),
            virtualControlsOverlayView.topAnchor.constraint(equalTo: gameView.topAnchor),
            virtualControlsOverlayView.bottomAnchor.constraint(equalTo: gameView.bottomAnchor)
        ])
    }

    private func makeEngineCore() -> any EngineCore {
        makeRacingEngineCore()
    }

    private func makeRacingEngineCore() -> RacingGameEngine {
        RacingGameEngine(
            sceneAssembler: RacingSceneAssembler(
                assetCatalog: resolvedMeshAssetCatalog()
            )
        )
    }

    private func makePreviewEngineCore() -> CarPreviewEngine {
        CarPreviewEngine(assetCatalog: resolvedMeshAssetCatalog())
    }

    private func makeRacingAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
        validateAssetCatalog(
            requiredAssetIDs: Self.racingAssetIDs,
            failureLogKind: "racingAssetCatalogFailed"
        )
    }

    private func makePreviewAssetCatalogResult() -> Result<MeshAssetCatalog, Error> {
        validateAssetCatalog(
            requiredAssetIDs: [Self.previewAssetID],
            failureLogKind: "previewAssetCatalogFailed"
        )
    }

    private func validateAssetCatalog(
        requiredAssetIDs: [RenderMeshAssetID],
        failureLogKind: String
    ) -> Result<MeshAssetCatalog, Error> {
        do {
            let assetCatalog = try MeshAssetCatalog()
            for assetID in requiredAssetIDs {
                _ = try assetCatalog.loadAsset(id: assetID.rawValue)
            }
            return .success(assetCatalog)
        } catch {
            let assetIDSummary = requiredAssetIDs.map(\.rawValue).joined(separator: ",")
            NSLog(
                "[iOSViewController] kind=%@ assetIDs=%@ bundle=%@ error=%@",
                failureLogKind,
                assetIDSummary,
                Bundle.main.bundleURL.path,
                String(describing: error)
            )
            return .failure(error)
        }
    }

    private func resolvedMeshAssetCatalog() -> MeshAssetCatalog? {
        switch meshAssetCatalogResult {
        case .success(let assetCatalog):
            return assetCatalog
        case .failure:
            return nil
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

    private func makeCombinedMetalFrameDrawer() -> CombinedMetalFrameDrawer? {
        guard let sceneMetalRenderer else {
            return nil
        }

        guard let combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
            deviceProvider: gameView,
            drawScheduler: gameView,
            sceneRenderer: sceneMetalRenderer,
            overlayRenderers: combinedMetalOverlayRenderers
        ) else {
            NSLog("[iOSViewController] kind=combinedMetalFrameDrawerInitFailed")
            return nil
        }

        return combinedMetalFrameDrawer
    }
}
#endif
