//
//  macOSGameView.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(macOS)
import AppKit
import MetalKit
import QuartzCore

final class macOSGameView: MTKView, MTKViewDelegate, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    weak var runtime: GameRuntime?
    weak var metalFrameDrawer: (any MetalFrameDrawing)?
    private var mouseTrackingArea: NSTrackingArea?
    private var drawRequestSequence: UInt64 = 0
    private var drawEntrySequence: UInt64 = 0

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())

        configureMetalSurface()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override var isFlipped: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            handleFocusLost()
            return
        }

        window?.acceptsMouseMovedEvents = true
        activateInputFocus()
    }

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("macOSGameView requires a Metal device to host an MTKView surface")
        }

        delegate = self
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = true
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
        depthStencilPixelFormat = .depth32Float
        clearDepth = 1
        clearColor = MTLClearColor(
            red: 0.11,
            green: 0.11,
            blue: 0.12,
            alpha: 1
        )
    }

    override func updateTrackingAreas() {
        if let mouseTrackingArea {
            removeTrackingArea(mouseTrackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: .zero,
            options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )

        addTrackingArea(trackingArea)
        mouseTrackingArea = trackingArea

        super.updateTrackingAreas()
    }

    func activateInputFocus() {
        window?.acceptsMouseMovedEvents = true
        window?.makeFirstResponder(self)
    }

    func handleFocusLost() {
        window?.acceptsMouseMovedEvents = false
        runtime?.onFocusLost()
    }

    func handleFocusGained() {
        activateInputFocus()
        runtime?.onFocusGained()
    }

    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
        let scale = max(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1, 1)
        let safeArea = safeAreaInsets
        let drawablePixelSize = normalizedDrawablePixelSize()
        let surfacePixelSize = CGSize(
            width: bounds.width * scale,
            height: bounds.height * scale
        )

        return RenderSurfaceSnapshot(
            logicalSize: bounds.size,
            surfacePixelSize: surfacePixelSize,
            drawablePixelSize: drawablePixelSize,
            scale: scale,
            safeAreaInsets: RuntimeInsets(
                top: safeArea.top,
                left: safeArea.left,
                bottom: safeArea.bottom,
                right: safeArea.right
            ),
            isVisible: isRenderingHostVisible && drawablePixelSize != nil
        )
    }

    private func normalizedDrawablePixelSize() -> CGSize? {
        guard drawableSize.width > 0, drawableSize.height > 0 else {
            return nil
        }

        return drawableSize
    }

    var metalDevice: MTLDevice? {
        device
    }

    /// Requests one host-owned draw attempt for the latest cached frame.
    /// This is intentionally only a scheduling entry point; callers must not
    /// assume a drawable exists yet or bypass the host with their own lookup.
    func requestDraw() {
        drawRequestSequence += 1
        logRenderEvent(kind: "requestDraw", sequence: drawRequestSequence)
        guard isDrawableSurfaceReady else {
            return
        }

        needsDisplay = true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Runtime samples the latest surface metrics on the next frame tick.
    }

    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle. Future
    /// car preview, track, and HUD rendering must still enter through this
    /// host-owned draw callback instead of opening a second drawable path.
    func draw(in view: MTKView) {
        drawEntrySequence += 1
        logRenderEvent(kind: "drawIn", sequence: drawEntrySequence, view: view)
        guard view === self,
              isDrawableSurfaceReady,
              let renderTarget = makeCurrentRenderTarget(for: view) else {
            return
        }

        metalFrameDrawer?.drawPendingFrame(to: renderTarget)
    }

    /// Returns a render target owned by the current `draw(in:)` pass.
    /// Keep this helper private and call it only from `draw(in:)` so no other
    /// code can cache drawables across frames or touch them again after `present`.
    private func makeCurrentRenderTarget(for view: MTKView) -> MetalRenderTarget? {
        guard let currentDrawable = view.currentDrawable,
              let currentRenderPassDescriptor = view.currentRenderPassDescriptor else {
            return nil
        }

        return MetalRenderTarget(
            renderPassDescriptor: currentRenderPassDescriptor,
            drawable: currentDrawable,
            colorPixelFormat: colorPixelFormat,
            depthStencilPixelFormat: depthStencilPixelFormat
        )
    }

    private var isRenderingHostVisible: Bool {
        window != nil && !isHidden && bounds.width > 0 && bounds.height > 0
    }

    private var isDrawableSurfaceReady: Bool {
        isRenderingHostVisible && device != nil && normalizedDrawablePixelSize() != nil
    }

    private func logRenderEvent(kind: String, sequence: UInt64, view: MTKView? = nil) {
        guard shouldLog(sequence: sequence) else {
            return
        }

        let drawableSize = (view ?? self).drawableSize
        let fields = [
            "kind=\(kind)",
            "sequence=\(sequence)",
            "visible=\(isRenderingHostVisible)",
            "drawableReady=\(isDrawableSurfaceReady)",
            "window=\(window != nil)",
            String(format: "bounds=(%.1f,%.1f)", bounds.width, bounds.height),
            String(format: "drawableSize=(%.1f,%.1f)", drawableSize.width, drawableSize.height)
        ]
        NSLog("[macOSGameView] %@", fields.joined(separator: " "))
    }

    private func shouldLog(sequence: UInt64) -> Bool {
        sequence <= 5 || sequence.isMultiple(of: 120)
    }

    override func keyDown(with event: NSEvent) {
        forwardKeyEvent(event, isDown: true)
    }

    override func keyUp(with event: NSEvent) {
        forwardKeyEvent(event, isDown: false)
    }

    override func flagsChanged(with event: NSEvent) {
        guard let runtime, let isDown = modifierKeyState(for: event) else {
            return
        }

        let keyCode = KeyCode(event.keyCode)
        if isDown {
            runtime.onRawInput(.keyDown(keyCode))
        } else {
            runtime.onRawInput(.keyUp(keyCode))
        }
    }

    override func mouseMoved(with event: NSEvent) {
        forwardPointerEvent(event)
    }

    override func mouseDragged(with event: NSEvent) {
        forwardPointerEvent(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        forwardPointerEvent(event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        forwardPointerEvent(event)
    }

    override func mouseDown(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: true)
    }

    override func mouseUp(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: false)
    }

    override func rightMouseDown(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: true)
    }

    override func rightMouseUp(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: false)
    }

    override func otherMouseDown(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: true)
    }

    override func otherMouseUp(with event: NSEvent) {
        forwardMouseButtonEvent(event, isDown: false)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let runtime else { return }

        let delta = CGVector(
            dx: -event.scrollingDeltaX,
            dy: -event.scrollingDeltaY
        )
        runtime.onRawInput(.scroll(delta: delta))
    }

    private func forwardKeyEvent(_ event: NSEvent, isDown: Bool) {
        guard let runtime else { return }

        let keyCode = KeyCode(event.keyCode)
        if isDown {
            runtime.onRawInput(.keyDown(keyCode))
        } else {
            runtime.onRawInput(.keyUp(keyCode))
        }
    }

    private func forwardPointerEvent(_ event: NSEvent) {
        guard let runtime else { return }

        let position = pointerPosition(for: event)
        let delta = CGVector(dx: event.deltaX, dy: -event.deltaY)
        runtime.onRawInput(.mouseMove(position: position, delta: delta))
    }

    private func forwardMouseButtonEvent(_ event: NSEvent, isDown: Bool) {
        guard let runtime else { return }

        let position = pointerPosition(for: event)
        let button = mouseButton(for: Int(event.buttonNumber))

        if isDown {
            runtime.onRawInput(.mouseButtonDown(button: button, position: position))
        } else {
            runtime.onRawInput(.mouseButtonUp(button: button, position: position))
        }
    }

    private func pointerPosition(for event: NSEvent) -> CGPoint {
        let location = convert(event.locationInWindow, from: nil)
        return CGPoint(x: location.x, y: location.y)
    }

    private func mouseButton(for buttonNumber: Int) -> MouseButton {
        switch buttonNumber {
        case 0:
            return .left
        case 1:
            return .right
        case 2:
            return .middle
        default:
            return .other(buttonNumber)
        }
    }

    private func modifierKeyState(for event: NSEvent) -> Bool? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        switch event.keyCode {
        case 54, 55:
            return flags.contains(.command)
        case 56, 60:
            return flags.contains(.shift)
        case 58, 61:
            return flags.contains(.option)
        case 59, 62:
            return flags.contains(.control)
        case 57:
            return flags.contains(.capsLock)
        case 63:
            return flags.contains(.function)
        default:
            return nil
        }
    }
}
#endif
