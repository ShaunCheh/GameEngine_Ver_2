//
//  macOSDisplayLinkFrameDriver.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(macOS)
import AppKit
import QuartzCore

@MainActor
final class macOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private weak var hostView: NSView?
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    func attach(to view: NSView) {
        hostView = view
    }

    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void) {
        frameHandler = handler
    }

    func start() {
        if let displayLink {
            lastTimestamp = nil
            displayLink.isPaused = false
            return
        }

        guard let hostView else {
            assertionFailure("macOSDisplayLinkFrameDriver requires a host view before start()")
            return
        }

        let displayLink = hostView.displayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
        displayLink.add(to: .main, forMode: .common)

        self.displayLink = displayLink
        lastTimestamp = nil
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = nil
    }

    func pause() {
        displayLink?.isPaused = true
    }

    func resume() {
        lastTimestamp = nil
        displayLink?.isPaused = false
    }

    @objc
    private func onDisplayLinkTick(_ displayLink: CADisplayLink) {
        let deltaTime: TimeInterval

        if let lastTimestamp {
            deltaTime = max(displayLink.timestamp - lastTimestamp, 0)
        } else {
            deltaTime = max(displayLink.targetTimestamp - displayLink.timestamp, 0)
        }

        lastTimestamp = displayLink.timestamp
        frameHandler?(deltaTime)
    }
}
#endif
