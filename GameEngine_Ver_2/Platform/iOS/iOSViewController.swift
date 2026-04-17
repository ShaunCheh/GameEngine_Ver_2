//
//  iOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import UIKit

/// iOS reuses the same runtime and Metal submission chain while also hosting
/// virtual controls. The first car-model milestone lands on the macOS
/// single-surface path before this split-viewport assembly adopts it.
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
    private lazy var virtualControlsMetalRenderer: VirtualControlsMetalRenderer? = {
        guard virtualControlsRenderMode == .metal,
              let device = gameView.metalDevice else {
            return nil
        }

        return VirtualControlsMetalRenderer(device: device)
    }()
    private lazy var combinedMetalOverlayRenderers: [any MetalComposableRenderer] = {
        var renderers: [any MetalComposableRenderer] = []
        if let virtualControlsMetalRenderer {
            renderers.append(virtualControlsMetalRenderer)
        }
        return renderers
    }()
    private lazy var combinedMetalFrameDrawer: CombinedMetalFrameDrawer? = {
        guard let sceneMetalRenderer else {
            return nil
        }

        return CombinedMetalFrameDrawer(
            deviceProvider: gameView,
            drawScheduler: gameView,
            sceneRenderer: sceneMetalRenderer,
            overlayRenderers: combinedMetalOverlayRenderers
        )
    }()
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
}
#endif
