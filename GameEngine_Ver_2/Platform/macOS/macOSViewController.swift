//
//  macOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(macOS)
import AppKit

final class macOSViewController: NSViewController {
    private let engineCore = PlaceholderEngineCore()
    private lazy var runtime = GameRuntime(engine: engineCore)
    private lazy var gameView = macOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        gameView.activateInputFocus()
        runtime.start()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        runtime.stop()
    }
}
#endif
