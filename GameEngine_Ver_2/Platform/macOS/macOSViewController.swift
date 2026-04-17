//
//  macOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(macOS)
import AppKit

/// The macOS single-surface assembly is the first validation path for the
/// upcoming car-model milestone. Keep this controller focused on wiring the
/// runtime, host view, and renderer chain rather than growing gameplay logic.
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

    deinit {
        NotificationCenter.default.removeObserver(self)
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
}
#endif
