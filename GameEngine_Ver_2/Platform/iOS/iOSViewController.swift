//
//  iOSViewController.swift
//  GameEngine_Ver_2
//
//  Created by Shaun on 2026/4/9.
//

#if os(iOS)
import UIKit

final class iOSViewController: UIViewController {
    private let engineCore = PlaceholderEngineCore()
    private let frameDriver = iOSDisplayLinkFrameDriver()
    private lazy var runtime = GameRuntime(engine: engineCore, frameDriver: frameDriver)
    private lazy var gameView = iOSGameView(runtime: runtime)

    override func loadView() {
        view = gameView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        runtime.start()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        gameView.activateInputFocus()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        runtime.stop()
    }
}
#endif
