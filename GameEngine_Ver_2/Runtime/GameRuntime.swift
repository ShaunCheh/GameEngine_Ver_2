//
//  GameRuntime.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
final class GameRuntime {
    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem

    init(
        engine: any EngineCore,
        frameDriver: any FrameDriver,
        inputQueue: InputQueue,
        inputSystem: InputSystem
    ) {
        self.engine = engine
        self.frameDriver = frameDriver
        self.inputQueue = inputQueue
        self.inputSystem = inputSystem

        self.frameDriver.installFrameHandler { [weak self] deltaTime in
            self?.onFrame(deltaTime: deltaTime)
        }
    }

    convenience init(engine: any EngineCore) {
        self.init(
            engine: engine,
            frameDriver: ManualFrameDriver(),
            inputQueue: InputQueue(),
            inputSystem: InputSystem()
        )
    }

    func start() {
        frameDriver.start()
    }

    func stop() {
        frameDriver.stop()
        clearInputState()
    }

    func pause() {
        frameDriver.pause()
    }

    func resume() {
        frameDriver.resume()
    }

    func onRawInput(_ event: RawInputEvent) {
        inputQueue.enqueue(event)
    }

    func onFocusLost() {
        pause()
        inputQueue.clear()
        inputSystem.clearTransientState()
    }

    func onFocusGained() {
        inputSystem.resetFrameBoundary()
        resume()
    }

    func onFrame(deltaTime: TimeInterval) {
        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }

    private func clearInputState() {
        inputQueue.clear()
        inputSystem.clearTransientState()
    }
}
