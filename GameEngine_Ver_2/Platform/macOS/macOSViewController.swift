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
    private let frameDriver = macOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = macOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
        frameDriver.attach(to: gameView)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        runtime.start()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        gameView.activateInputFocus()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        runtime.stop()
    }
}
#endif
