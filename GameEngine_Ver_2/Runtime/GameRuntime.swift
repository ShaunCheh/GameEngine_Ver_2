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
        logFrame(deltaTime: deltaTime, pendingEventCount: pendingEvents.count, inputFrame: inputFrame)
        engine.update(deltaTime: deltaTime, input: inputFrame)
    }

    private func clearInputState() {
        inputQueue.clear()
        inputSystem.clearTransientState()
    }

    private func logFrame(deltaTime: TimeInterval, pendingEventCount: Int, inputFrame: InputFrame) {
        let hasInputChanges =
            pendingEventCount > 0
            || !inputFrame.pressedKeysThisFrame.isEmpty
            || !inputFrame.releasedKeysThisFrame.isEmpty
            || !inputFrame.pressedMouseButtonsThisFrame.isEmpty
            || !inputFrame.releasedMouseButtonsThisFrame.isEmpty
            || !isZero(inputFrame.pointerDelta)
            || !isZero(inputFrame.scrollDelta)
            || !inputFrame.changedTouches.isEmpty

        guard hasInputChanges || frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }

        let deltaMilliseconds = deltaTime * 1000
        var message = String(
            format: "[GameRuntime] frame=%llu dt=%.2fms pendingEvents=%d",
            frameIndex,
            deltaMilliseconds,
            pendingEventCount
        )

        if hasInputChanges {
            message += " \(inputSummary(from: inputFrame))"
        }

        NSLog("%@", message)
    }

    private func inputSummary(from inputFrame: InputFrame) -> String {
        let keysDown = formatKeyCodes(inputFrame.pressedKeys)
        let keysPressed = formatKeyCodes(inputFrame.pressedKeysThisFrame)
        let keysReleased = formatKeyCodes(inputFrame.releasedKeysThisFrame)
        let mouseButtonsDown = formatMouseButtons(inputFrame.pressedMouseButtons)
        let mouseButtonsPressed = formatMouseButtons(inputFrame.pressedMouseButtonsThisFrame)
        let mouseButtonsReleased = formatMouseButtons(inputFrame.releasedMouseButtonsThisFrame)
        let pointerPosition = formatPoint(inputFrame.pointerPosition)
        let pointerDelta = formatVector(inputFrame.pointerDelta)
        let scrollDelta = formatVector(inputFrame.scrollDelta)
        let touchesBegan = formatTouches(inputFrame.touchesBeganThisFrame)
        let touchesMoved = formatTouches(inputFrame.touchesMovedThisFrame)
        let touchesEnded = formatTouches(inputFrame.touchesEndedThisFrame)
        let touchesCancelled = formatTouches(inputFrame.touchesCancelledThisFrame)

        return """
        keysDown=\(keysDown) keysPressed=\(keysPressed) keysReleased=\(keysReleased) mouseDown=\(mouseButtonsDown) mousePressed=\(mouseButtonsPressed) mouseReleased=\(mouseButtonsReleased) pointer=\(pointerPosition) pointerDelta=\(pointerDelta) scrollDelta=\(scrollDelta) activeTouches=\(inputFrame.activeTouches.count) touchesBegan=\(touchesBegan) touchesMoved=\(touchesMoved) touchesEnded=\(touchesEnded) touchesCancelled=\(touchesCancelled)
        """
    }

    private func formatKeyCodes(_ keyCodes: Set<KeyCode>) -> String {
        let values = keyCodes.map(\.rawValue).sorted()
        return values.isEmpty ? "[]" : "[\(values.map(String.init).joined(separator: ","))]"
    }

    private func formatTouches(_ touches: [TouchPoint]) -> String {
        guard !touches.isEmpty else {
            return "[]"
        }

        let entries = touches.map { touch in
            let location = String(format: "(%.1f,%.1f)", touch.location.x, touch.location.y)
            let delta = String(format: "(%.1f,%.1f)", touch.delta.dx, touch.delta.dy)
            return "#\(touch.id):\(touch.phase.rawValue)@\(location)Δ\(delta)"
        }

        return "[\(entries.joined(separator: ", "))]"
    }

    private func formatMouseButtons(_ buttons: Set<MouseButton>) -> String {
        guard !buttons.isEmpty else {
            return "[]"
        }

        let entries = buttons.map { button in
            switch button {
            case .left:
                return "L"
            case .right:
                return "R"
            case .middle:
                return "M"
            case let .other(value):
                return "O\(value)"
            }
        }
        .sorted()

        return "[\(entries.joined(separator: ","))]"
    }

    private func formatPoint(_ point: CGPoint?) -> String {
        guard let point else {
            return "nil"
        }

        return String(format: "(%.1f,%.1f)", point.x, point.y)
    }

    private func formatVector(_ vector: CGVector) -> String {
        String(format: "(%.1f,%.1f)", vector.dx, vector.dy)
    }

    private func isZero(_ vector: CGVector) -> Bool {
        vector.dx == .zero && vector.dy == .zero
    }
}
