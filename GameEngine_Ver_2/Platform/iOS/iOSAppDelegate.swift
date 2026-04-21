//
//  iOSAppDelegate.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import CoreGraphics
import UIKit

@main
final class iOSAppDelegate: UIResponder, UIApplicationDelegate {
    private struct LaunchConfiguration {
        var virtualControlsRenderMode: iOSVirtualControlsRenderMode = .metal
        var virtualControlsInputMode: VirtualControlsInputMode = .sliders
        var splitViewportConfiguration = SplitVerticalViewportConfiguration()
    }

    private enum LaunchEnvironmentKey {
        static let virtualControlsRenderMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_RENDER_MODE"
        static let virtualControlsInputMode = "GAMEENGINE_IOS_VIRTUAL_CONTROLS_INPUT_MODE"
        static let gameplayHeightRatio = "GAMEENGINE_IOS_GAMEPLAY_HEIGHT_RATIO"
    }

    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let launchConfiguration = resolvedLaunchConfiguration()
        let viewController = iOSViewController(
            virtualControlsRenderMode: launchConfiguration.virtualControlsRenderMode,
            virtualControlsInputMode: launchConfiguration.virtualControlsInputMode,
            splitViewportConfiguration: launchConfiguration.splitViewportConfiguration
        )
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = viewController
        window.backgroundColor = .systemBackground
        window.makeKeyAndVisible()
        self.window = window
        logLaunchConfiguration(launchConfiguration)
        return true
    }

    private func resolvedLaunchConfiguration() -> LaunchConfiguration {
        let environment = ProcessInfo.processInfo.environment
        var launchConfiguration = LaunchConfiguration()

        if let renderModeValue = environment[LaunchEnvironmentKey.virtualControlsRenderMode],
           let renderMode = iOSVirtualControlsRenderMode(launchEnvironmentValue: renderModeValue) {
            launchConfiguration.virtualControlsRenderMode = renderMode
        }

        if let inputModeValue = environment[LaunchEnvironmentKey.virtualControlsInputMode],
           let inputMode = VirtualControlsInputMode(launchEnvironmentValue: inputModeValue) {
            launchConfiguration.virtualControlsInputMode = inputMode
        }

        if let gameplayHeightRatioValue = environment[LaunchEnvironmentKey.gameplayHeightRatio],
           let gameplayHeightRatio = Double(gameplayHeightRatioValue) {
            launchConfiguration.splitViewportConfiguration.gameplayHeightRatio = CGFloat(gameplayHeightRatio)
        }

        return launchConfiguration
    }

    private func logLaunchConfiguration(_ launchConfiguration: LaunchConfiguration) {
        let renderModeLabel = launchConfiguration.virtualControlsRenderMode == .metal ? "metal" : "uiView"
        let inputModeLabel = launchConfiguration.virtualControlsInputMode.rawValue
        NSLog(
            "[iOSAppDelegate] splitViewport gameplayHeightRatio=%.2f renderMode=%@ inputMode=%@",
            launchConfiguration.splitViewportConfiguration.gameplayHeightRatio,
            renderModeLabel,
            inputModeLabel
        )
    }
}

private extension iOSVirtualControlsRenderMode {
    init?(launchEnvironmentValue: String) {
        switch launchEnvironmentValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "metal":
            self = .metal
        case "uiview", "ui_view", "ui-view":
            self = .uiView
        default:
            return nil
        }
    }
}

#endif
