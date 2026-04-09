//
//  iOSGameView.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(iOS)
import UIKit

final class iOSGameView: UIView {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        backgroundColor = .systemBackground
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFirstResponder: Bool {
        true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        activateInputFocus()
    }

    func activateInputFocus() {
        guard window != nil else { return }
        _ = becomeFirstResponder()
    }
}
#endif
