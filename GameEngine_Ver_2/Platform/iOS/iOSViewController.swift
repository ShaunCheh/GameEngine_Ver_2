//
//  iOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import UIKit

final class iOSViewController: UIViewController {
    private let engineCore = TriangleDemoEngine()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private let virtualControlsSystem = VirtualControlsSystem()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)
    private lazy var metalRenderer = MetalRenderer(
        deviceProvider: gameView,
        drawScheduler: gameView
    )
    private let virtualControlsOverlayView = UIViewVirtualControlsOverlayView()
    private lazy var virtualControlsRenderer = UIViewVirtualControlsRenderer(overlayView: virtualControlsOverlayView)

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
        runtime.attachRenderSurfaceProvider(gameView)
        runtime.addFrameInputConsumer(virtualControlsSystem)
        if let metalRenderer {
            gameView.metalFrameDrawer = metalRenderer
            runtime.addFrameRenderer(metalRenderer)
        }
        runtime.addFrameRenderer(virtualControlsRenderer)
        installVirtualControlsOverlay()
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

    private func installVirtualControlsOverlay() {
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
