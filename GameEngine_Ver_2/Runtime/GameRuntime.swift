//
//  GameRuntime.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

import Foundation

@MainActor
final class GameRuntime {
    private enum RunState: String {
        case stopped
        case running
        case paused
    }

    private enum FocusState: String {
        case focused
        case unfocused
    }

    private enum PauseReason: String {
        case explicit
        case focusLost
    }

    private let engine: any EngineCore
    private let frameDriver: any FrameDriver
    private let inputQueue: InputQueue
    private let inputSystem: InputSystem
    private let viewportPolicy: ViewportPolicy
    private var renderSurfaceProvider: (any RenderSurfaceProviding)?
    private var frameInputConsumers: [any RuntimeFrameInputConsumer] = []
    private var frameRenderers: [any RuntimeFrameRenderer] = []
    private var runState: RunState = .stopped
    private var focusState: FocusState = .focused
    private var pauseReason: PauseReason?
    private var suppressedInputEventCount = 0
    private var lastLoggedPresentation: PresentationState?

    private(set) var frameIndex: UInt64 = 0
    private(set) var lastDeltaTime: TimeInterval = 0

    init(
        engine: any EngineCore,
        frameDriver: any FrameDriver,
        inputQueue: InputQueue,
        inputSystem: InputSystem,
        viewportPolicy: ViewportPolicy = .singleFullSurface
    ) {
        self.engine = engine
        self.frameDriver = frameDriver
        self.inputQueue = inputQueue
        self.inputSystem = inputSystem
        self.viewportPolicy = viewportPolicy

        self.frameDriver.installFrameHandler { [weak self] deltaTime in
            self?.onFrame(deltaTime: deltaTime)
        }
    }

    convenience init(
        engine: any EngineCore,
        frameDriver: any FrameDriver,
        viewportPolicy: ViewportPolicy
    ) {
        self.init(
            engine: engine,
            frameDriver: frameDriver,
            inputQueue: InputQueue(),
            inputSystem: InputSystem(),
            viewportPolicy: viewportPolicy
        )
    }

    convenience init(engine: any EngineCore, frameDriver: any FrameDriver) {
        self.init(engine: engine, frameDriver: frameDriver, viewportPolicy: .singleFullSurface)
    }

    convenience init(engine: any EngineCore, viewportPolicy: ViewportPolicy) {
        self.init(
            engine: engine,
            frameDriver: ManualFrameDriver(),
            viewportPolicy: viewportPolicy
        )
    }

    convenience init(engine: any EngineCore) {
        self.init(engine: engine, viewportPolicy: .singleFullSurface)
    }

    func attachRenderSurfaceProvider(_ provider: any RenderSurfaceProviding) {
        renderSurfaceProvider = provider
    }

    func addFrameInputConsumer(_ consumer: any RuntimeFrameInputConsumer) {
        frameInputConsumers.append(consumer)
    }

    func addFrameRenderer(_ renderer: any RuntimeFrameRenderer) {
        frameRenderers.append(renderer)
    }

    func start() {
        guard runState == .stopped else { return }

        invalidateFrameRenderers()
        let clearedPendingEvents = clearInputState()
        frameIndex = 0
        lastDeltaTime = 0
        focusState = .focused
        pauseReason = nil
        suppressedInputEventCount = 0
        lastLoggedPresentation = nil
        inputSystem.resetFrameBoundary()
        runState = .running
        frameDriver.start()
        logLifecycle(event: "started", clearedPendingEvents: clearedPendingEvents)
    }

    func stop() {
        guard runState != .stopped else { return }

        let stoppedAtFrame = frameIndex
        let suppressedInputEvents = consumeSuppressedInputEventCount()
        frameDriver.stop()
        invalidateFrameRenderers()
        runState = .stopped
        pauseReason = nil
        let clearedPendingEvents = clearInputState()
        lastDeltaTime = 0
        lastLoggedPresentation = nil
        logLifecycle(
            event: "stopped",
            clearedPendingEvents: clearedPendingEvents,
            suppressedInputEvents: suppressedInputEvents,
            frameOverride: stoppedAtFrame
        )
        frameIndex = 0
    }

    func pause() {
        setPaused(reason: .explicit, lifecycleEvent: "paused")
    }

    func resume() {
        guard runState == .paused, focusState == .focused else { return }

        runState = .running
        pauseReason = nil
        inputSystem.resetFrameBoundary()
        frameDriver.resume()
        logLifecycle(event: "resumed", suppressedInputEvents: consumeSuppressedInputEventCount())
    }

    func onRawInput(_ event: RawInputEvent) {
        guard acceptsRawInput else {
            suppressedInputEventCount += 1
            return
        }

        inputQueue.enqueue(event)
    }

    func onFocusLost() {
        guard focusState == .focused else { return }

        focusState = .unfocused

        if runState == .running {
            setPaused(reason: .focusLost, lifecycleEvent: "focusLost")
            return
        }

        invalidateFrameRenderers()
        let clearedPendingEvents = clearInputState()
        logLifecycle(event: "focusLost", clearedPendingEvents: clearedPendingEvents)
    }

    func onFocusGained() {
        guard focusState == .unfocused else { return }

        focusState = .focused

        if runState == .paused, pauseReason == .focusLost {
            runState = .running
            pauseReason = nil
            inputSystem.resetFrameBoundary()
            frameDriver.resume()
        }

        logLifecycle(event: "focusGained", suppressedInputEvents: consumeSuppressedInputEventCount())
    }

    func onFrame(deltaTime: TimeInterval) {
        guard runState == .running else { return }

        frameIndex += 1
        lastDeltaTime = deltaTime

        let pendingEvents = inputQueue.drainPendingEvents()
        let rawInputFrame = inputSystem.sampleFrame(consuming: pendingEvents)
        let renderSurface = currentRenderSurfaceSnapshot()
        let presentation = currentPresentationState(from: renderSurface)
        let viewportLayout = currentViewportLayout(from: presentation)
        var frameContext = RuntimeFrameContext(
            frameIndex: frameIndex,
            deltaTime: deltaTime,
            rawInput: rawInputFrame,
            gameplayInput: rawInputFrame,
            renderSurface: renderSurface,
            presentation: presentation,
            viewportLayout: viewportLayout,
            renderFrameSnapshot: nil,
            virtualControls: nil,
            raceOverlayActions: .none
        )

        dispatchFrameInputConsumers(&frameContext)
        let presentationChanged = presentation != lastLoggedPresentation
        logFrame(
            deltaTime: deltaTime,
            pendingEventCount: pendingEvents.count,
            inputFrame: frameContext.rawInput,
            virtualControls: frameContext.virtualControls,
            presentation: frameContext.presentation,
            presentationChanged: presentationChanged
        )
        lastLoggedPresentation = presentation
        updateEngine(with: frameContext)
        // Preserve the simulation -> snapshot -> renderer handoff order.
        // Future racing systems still live behind the engine boundary, then
        // publish immutable render data here for the renderer chain to consume.
        frameContext.renderFrameSnapshot = currentRenderFrameSnapshot()
        dispatchFrameRenderers(frameContext)
    }

    private var acceptsRawInput: Bool {
        runState == .running && focusState == .focused
    }

    private var pauseReasonLabel: String {
        pauseReason?.rawValue ?? "none"
    }

    private func setPaused(reason: PauseReason, lifecycleEvent: String) {
        guard runState == .running else { return }

        let clearedPendingEvents = clearInputState()
        runState = .paused
        pauseReason = reason
        frameDriver.pause()
        invalidateFrameRenderers()
        logLifecycle(event: lifecycleEvent, clearedPendingEvents: clearedPendingEvents)
    }

    @discardableResult
    private func clearInputState() -> Int {
        let clearedPendingEvents = inputQueue.clear()
        inputSystem.clearTransientState()
        return clearedPendingEvents
    }

    private func consumeSuppressedInputEventCount() -> Int {
        let count = suppressedInputEventCount
        suppressedInputEventCount = 0
        return count
    }

    private func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot? {
        renderSurfaceProvider?.currentRenderSurfaceSnapshot()
    }

    private func currentPresentationState(from renderSurface: RenderSurfaceSnapshot?) -> PresentationState? {
        renderSurface?.presentationState
    }

    private func currentViewportLayout(from presentation: PresentationState?) -> ViewportLayout? {
        guard let presentation else {
            return nil
        }

        return ViewportSystem.compute(
            presentation: presentation,
            policy: viewportPolicy
        )
    }

    private func dispatchFrameInputConsumers(_ context: inout RuntimeFrameContext) {
        for consumer in frameInputConsumers {
            consumer.processFrameInput(&context)
        }
    }

    private func dispatchFrameRenderers(_ context: RuntimeFrameContext) {
        for renderer in frameRenderers {
            renderer.renderFrame(context)
        }
    }

    private func invalidateFrameRenderers() {
        for renderer in frameRenderers {
            (renderer as? any RuntimeFrameRendererLifecycleAware)?.invalidatePendingFrame()
        }
    }

    private func currentRenderFrameSnapshot() -> RenderFrameSnapshot? {
        (engine as? any RenderableEngineCore)?.currentRenderFrameSnapshot()
    }

    private func updateEngine(with context: RuntimeFrameContext) {
        if let engine = engine as? any RaceOverlayAwareEngineCore {
            engine.update(
                deltaTime: context.deltaTime,
                input: context.gameplayInput,
                virtualControls: context.virtualControls ?? .disabled,
                raceOverlayActions: context.raceOverlayActions
            )
            return
        }

        if let engine = engine as? any VirtualControlsAwareEngineCore {
            engine.update(
                deltaTime: context.deltaTime,
                input: context.gameplayInput,
                virtualControls: context.virtualControls ?? .disabled
            )
            return
        }

        engine.update(deltaTime: context.deltaTime, input: context.gameplayInput)
    }

    private func logLifecycle(
        event: String,
        clearedPendingEvents: Int = 0,
        suppressedInputEvents: Int = 0,
        frameOverride: UInt64? = nil
    ) {
        var fields = [
            "kind=lifecycle",
            "event=\(event)",
            "state=\(runState.rawValue)",
            "focus=\(focusState.rawValue)",
            "pauseReason=\(pauseReasonLabel)",
            "frame=\(frameOverride ?? frameIndex)",
            "acceptingInput=\(acceptsRawInput)"
        ]

        if clearedPendingEvents > 0 {
            fields.append("clearedPendingEvents=\(clearedPendingEvents)")
        }

        if suppressedInputEvents > 0 {
            fields.append("suppressedInputs=\(suppressedInputEvents)")
        }

        let renderSurface = currentRenderSurfaceSnapshot()
        if let presentationSummary = presentationSummary(currentPresentationState(from: renderSurface)) {
            fields.append("presentation={\(presentationSummary)}")
        }

        NSLog("[GameRuntime] %@", fields.joined(separator: " "))
    }

    private func logFrame(
        deltaTime: TimeInterval,
        pendingEventCount: Int,
        inputFrame: InputFrame,
        virtualControls: VirtualControlsState?,
        presentation: PresentationState?,
        presentationChanged: Bool
    ) {
        let hasInputChanges =
            pendingEventCount > 0
            || !inputFrame.pressedKeysThisFrame.isEmpty
            || !inputFrame.releasedKeysThisFrame.isEmpty
            || !inputFrame.pressedMouseButtonsThisFrame.isEmpty
            || !inputFrame.releasedMouseButtonsThisFrame.isEmpty
            || !isZero(inputFrame.pointerDelta)
            || !isZero(inputFrame.scrollDelta)
            || !inputFrame.changedTouches.isEmpty
            || hasVirtualControlsChanges(virtualControls)

        guard hasInputChanges || presentationChanged || frameIndex <= 5 || frameIndex.isMultiple(of: 120) else { return }

        let deltaMilliseconds = deltaTime * 1000
        var fields = [
            "kind=frame",
            "state=\(runState.rawValue)",
            "focus=\(focusState.rawValue)",
            "pauseReason=\(pauseReasonLabel)",
            "frame=\(frameIndex)",
            String(format: "dt=%.2fms", deltaMilliseconds),
            "pendingEvents=\(pendingEventCount)"
        ]

        if hasInputChanges {
            fields.append("input={\(inputSummary(from: inputFrame))}")
        }

        if let virtualControlsSummary = virtualControlsSummary(virtualControls) {
            fields.append("virtualControls={\(virtualControlsSummary)}")
        }

        if let presentationSummary = presentationSummary(presentation) {
            fields.append("presentation={\(presentationSummary)}")
        }

        NSLog("[GameRuntime] %@", fields.joined(separator: " "))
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

    private func presentationSummary(_ presentation: PresentationState?) -> String? {
        guard let presentation else {
            return nil
        }

        let logicalSize = String(format: "(%.1f,%.1f)", presentation.logicalSize.width, presentation.logicalSize.height)
        let surfacePixelSize = String(
            format: "(%.1f,%.1f)",
            presentation.surfacePixelSize.width,
            presentation.surfacePixelSize.height
        )
        let drawablePixelSize = String(
            format: "(%.1f,%.1f)",
            presentation.resolvedDrawablePixelSize.width,
            presentation.resolvedDrawablePixelSize.height
        )
        let safeArea = String(
            format: "(top=%.1f,left=%.1f,bottom=%.1f,right=%.1f)",
            presentation.safeAreaInsets.top,
            presentation.safeAreaInsets.left,
            presentation.safeAreaInsets.bottom,
            presentation.safeAreaInsets.right
        )

        return "logicalSize=\(logicalSize) surfacePixelSize=\(surfacePixelSize) drawablePixelSize=\(drawablePixelSize) scale=\(String(format: "%.2f", presentation.scale)) safeArea=\(safeArea) visible=\(presentation.isVisible)"
    }

    private func hasVirtualControlsChanges(_ virtualControls: VirtualControlsState?) -> Bool {
        guard let virtualControls, virtualControls.isEnabled else {
            return false
        }

        if virtualControls.axes.values.contains(where: { axisState in
            axisState.isActive || axisState.pressedThisFrame || axisState.releasedThisFrame
        }) {
            return true
        }

        return virtualControls.buttons.values.contains(where: { button in
            button.isPressed || button.pressedThisFrame || button.releasedThisFrame
        })
    }

    private func virtualControlsSummary(_ virtualControls: VirtualControlsState?) -> String? {
        guard let virtualControls, virtualControls.isEnabled else {
            return nil
        }

        let axisSummary = VirtualAxisKind.allCases.map { kind in
            let state = virtualControls.axisState(for: kind)
            return String(
                format: "%@(active=%@ value=%.2f)",
                kind.rawValue,
                state.isActive.description,
                state.value
            )
        }
        .joined(separator: ",")
        let buttonKinds = Set(
            (virtualControls.layout?.buttonLayouts.map(\.kind) ?? [])
                + Array(virtualControls.buttons.keys)
        )
        let buttonSummary = buttonKinds
            .sorted(by: { $0.rawValue < $1.rawValue })
            .map { kind in
                let state = virtualControls.buttonState(for: kind)
                return "\(kind.rawValue)(down=\(state.isPressed) pressed=\(state.pressedThisFrame) released=\(state.releasedThisFrame))"
            }
            .joined(separator: ",")
        let consumedTouchIDs = virtualControls.consumedTouchIds.sorted().map(String.init).joined(separator: ",")

        return "axes=[\(axisSummary)] buttons=[\(buttonSummary)] consumedTouchIds=[\(consumedTouchIDs)]"
    }
}
