//
//  iOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import UIKit

/// iOS reuses the same runtime and Metal submission chain while also hosting
/// virtual controls. Stage 4 keeps the split-viewport assembly on the same
/// preview-engine and scene-renderer path as macOS rather than growing a
/// separate iOS-only car presentation stack.
final class iOSViewController: UIViewController {
    private static let previewAssetID: RenderMeshAssetID = .lowPolyCar1

    private let virtualControlsRenderMode: iOSVirtualControlsRenderMode
    private let splitViewportConfiguration: SplitVerticalViewportConfiguration
    private lazy var meshAssetCatalogResult: Result<MeshAssetCatalog, Error> = makePreviewAssetCatalogResult()
    private lazy var engineCore = makeEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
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
        splitViewportConfiguration: SplitVerticalViewportConfiguration = SplitVerticalViewportConfiguration()
    ) {
        self.virtualControlsRenderMode = virtualControlsRenderMode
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
