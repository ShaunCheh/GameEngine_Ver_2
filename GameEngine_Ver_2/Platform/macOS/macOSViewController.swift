//
//  macOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(macOS)
import AppKit

/// The macOS single-surface assembly is the first validation path for the
/// car-preview milestone. Keep this controller focused on wiring the
/// runtime, host view, and renderer chain rather than growing gameplay logic.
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

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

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

    override func viewDidLoad() {
        super.viewDidLoad()
        installLifecycleObservers()
        runtime.start()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        gameView.handleFocusGained()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        gameView.handleFocusLost()
        runtime.stop()
    }

    private func installLifecycleObservers() {
        let notificationCenter = NotificationCenter.default
        notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidResignActive(_:)),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(applicationDidBecomeActive(_:)),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(windowDidResignKey(_:)),
            name: NSWindow.didResignKeyNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
    }

    @objc
    private func applicationDidResignActive(_ notification: Notification) {
        guard isViewLoaded, view.window != nil else { return }
        gameView.handleFocusLost()
    }

    @objc
    private func applicationDidBecomeActive(_ notification: Notification) {
        guard isViewLoaded, view.window != nil else { return }
        gameView.handleFocusGained()
    }

    @objc
    private func windowDidResignKey(_ notification: Notification) {
        guard isNotificationForHostingWindow(notification) else { return }
        gameView.handleFocusLost()
    }

    @objc
    private func windowDidBecomeKey(_ notification: Notification) {
        guard isNotificationForHostingWindow(notification) else { return }
        gameView.handleFocusGained()
    }

    private func isNotificationForHostingWindow(_ notification: Notification) -> Bool {
        guard let window = notification.object as? NSWindow else {
            return false
        }

        return window === view.window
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

    private func makeCombinedMetalFrameDrawer() -> CombinedMetalFrameDrawer? {
        guard let sceneMetalRenderer else {
            return nil
        }

        guard let combinedMetalFrameDrawer = CombinedMetalFrameDrawer(
            deviceProvider: gameView,
            drawScheduler: gameView,
            sceneRenderer: sceneMetalRenderer
        ) else {
            NSLog("[macOSViewController] kind=combinedMetalFrameDrawerInitFailed")
            return nil
        }

        return combinedMetalFrameDrawer
    }
}
#endif
