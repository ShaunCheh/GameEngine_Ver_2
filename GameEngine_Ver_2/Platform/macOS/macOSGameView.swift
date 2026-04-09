//
//  macOSGameView.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(macOS)
import AppKit

final class macOSGameView: NSView {
    weak var runtime: GameRuntime?

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        activateInputFocus()
    }

    func activateInputFocus() {
        window?.makeFirstResponder(self)
    }
}
#endif
