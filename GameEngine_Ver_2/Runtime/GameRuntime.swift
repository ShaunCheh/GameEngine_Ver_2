//
//  GameRuntime.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
final class GameRuntime {
    private enum RunState {
        case stopped
        case running
        case paused
    }

    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem
    private var runState: RunState = .stopped

    private(set) var frameIndex: UInt64 = 0
    private(set) var lastDeltaTime: TimeInterval = 0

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

    convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
        self.init(
            engine: engine,
            frameDriver: frameDriver,
            inputQueue: InputQueue(),
            inputSystem: InputSystem()
        )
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
        guard runState == .stopped else { return }

        frameIndex = 0
        lastDeltaTime = 0
        inputSystem.resetFrameBoundary()
        runState = .running
        frameDriver.start()
        NSLog("[GameRuntime] started")
    }

    func stop() {
        guard runState != .stopped else { return }

        frameDriver.stop()
        runState = .stopped
        frameIndex = 0
        lastDeltaTime = 0
        clearInputState()
        NSLog("[GameRuntime] stopped")
    }

    func pause() {
        guard runState == .running else { return }

        runState = .paused
        frameDriver.pause()
        NSLog("[GameRuntime] paused")
    }

    func resume() {
        guard runState == .paused else { return }

        runState = .running
        inputSystem.resetFrameBoundary()
        frameDriver.resume()
        NSLog("[GameRuntime] resumed")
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
        resume()
    }

    func onFrame(deltaTime: TimeInterval) {
        guard runState == .running else { return }

        frameIndex += 1
        lastDeltaTime = deltaTime

        let pendingEvents = inputQueue.drainPendingEvents()
        let inputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }

    private func clearInputState() {
        inputQueue.clear()
        inputSystem.clearTransientState()
    }

    private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int) {
        guard frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }

        let deltaMilliseconds = deltaTime * 1000
        let message = String(
            format: "[GameRuntime] frame=%llu dt=%.2fms pendingEvents=%d",
            frameIndex,
            deltaMilliseconds,
            pendingEventCount
        )
        NSLog("%@", message)
    }
}
