//
//  iOSDisplayLinkFrameDriver.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(iOS)
import QuartzCore
import UIKit

@MainActor
final class iOSDisplayLinkFrameDriver: NSObject, FrameDriver {
    private weak var hostView: UIView?
    private var frameHandler: ((TimeInterval) -> Void)?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?

    /// Stores the host view whose screen should drive display-link pacing.
    /// This keeps iOS setup aligned with the macOS path, where the frame driver
    /// is explicitly attached to the rendering host before `start()`.
    func attach(to view: UIView) {
        hostView = view

        if let displayLink {
            configure(displayLink, for: view)
        }
    }

    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void) {
        frameHandler = handler
    }

    func start() {
        if let displayLink {
            lastTimestamp = nil
            configure(displayLink)
            displayLink.isPaused = false
            return
        }

        guard let hostView else {
            assertionFailure("iOSDisplayLinkFrameDriver requires a host view before start()")
            return
        }

        let displayLink = CADisplayLink(target: self, selector: #selector(onDisplayLinkTick(_:)))
        configure(displayLink, for: hostView)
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
        if let displayLink {
            configure(displayLink)
            displayLink.isPaused = false
        }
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

    private func configure(_ displayLink: CADisplayLink) {
        guard let hostView else { return }
        configure(displayLink, for: hostView)
    }

    private func configure(_ displayLink: CADisplayLink, for hostView: UIView) {
        let screen = hostView.window?.screen ?? UIScreen.main
        displayLink.preferredFramesPerSecond = max(screen.maximumFramesPerSecond, 1)
    }
}
#endif
