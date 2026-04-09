//
//  FrameDriver.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
protocol FrameDriver: AnyObject {
    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void)
    func start()
    func stop()
    func pause()
    func resume()
}

@MainActor
final class ManualFrameDriver: FrameDriver {
    private var frameHandler: ((TimeInterval) -> Void)?
    private var isRunning = false
    private var isPaused = false

    func installFrameHandler(_ handler: @escaping (TimeInterval) -> Void) {
        frameHandler = handler
    }

    func start() {
        isRunning = true
        isPaused = false
    }

    func stop() {
        isRunning = false
        isPaused = false
    }

    func pause() {
        guard isRunning else { return }
        isPaused = true
    }

    func resume() {
        guard isRunning else { return }
        isPaused = false
    }

    func step(deltaTime: TimeInterval) {
        guard isRunning, !isPaused else { return }
        frameHandler?(deltaTime)
    }
}
