//
//  iOSGameView.swift
//  GameEngine_Ver_2
//
//  Created by Cursor on 2026/4/9.
//

#if os(iOS)
import MetalKit
import QuartzCore
import UIKit

final class iOSGameView: MTKView, MTKViewDelegate, RenderSurfaceProviding, MetalDeviceProviding, MetalDrawScheduling {
    weak var runtime: GameRuntime?
    weak var metalFrameDrawer: (any MetalFrameDrawing)?
    private var touchIdentifiers: [ObjectIdentifier: Int] = [:]
    private var nextTouchIdentifier = 1
    private var drawRequestSequence: UInt64 = 0
    private var drawEntrySequence: UInt64 = 0

    init(runtime: GameRuntime) {
        self.runtime = runtime
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())

        configureMetalSurface()
        backgroundColor = .systemBackground
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFirstResponder: Bool {
        true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            handleFocusLost()
            return
        }

        activateInputFocus()
    }

    private func configureMetalSurface() {
        if device == nil {
            assertionFailure("iOSGameView requires a Metal device to host an MTKView surface")
        }

        delegate = self
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = true
        isPaused = true
        colorPixelFormat = .bgra8Unorm_srgb
        depthStencilPixelFormat = .depth32Float
        clearDepth = 1
    }

    func activateInputFocus() {
        guard window != nil else { return }
        _ = becomeFirstResponder()
    }

    func handleFocusLost() {
        resetTouchTracking()
        runtime?.onFocusLost()
    }

    func handleFocusGained() {
        activateInputFocus()
        runtime?.onFocusGained()
    }

    func currentRenderSurfaceSnapshot() -> RenderSurfaceSnapshot {
        let scale = max(window?.screen.scale ?? contentScaleFactor, 1)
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

        setNeedsDisplay()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Runtime samples the latest surface metrics on the next frame tick.
    }

    /// This is the only legal onscreen drawable consumption entry point.
    /// Drawables and render pass descriptors must be acquired here so the host
    /// view, not runtime code, owns `MTKView`'s presentation lifecycle. Future
    /// car preview, track, HUD, and virtual-controls composition still need to
    /// converge on this host-owned draw callback.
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
        window != nil && !isHidden && alpha > 0 && bounds.width > 0 && bounds.height > 0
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
        NSLog("[iOSGameView] %@", fields.joined(separator: " "))
    }

    private func shouldLog(sequence: UInt64) -> Bool {
        sequence <= 5 || sequence.isMultiple(of: 120)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .began)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .moved)
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .ended)
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        forwardTouches(touches, phase: .cancelled)
        super.touchesCancelled(touches, with: event)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: true)
        super.pressesBegan(presses, with: event)
    }

    override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: true)
        super.pressesChanged(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: false)
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        forwardPresses(presses, isDown: false)
        super.pressesCancelled(presses, with: event)
    }

    private func forwardTouches(_ touches: Set<UITouch>, phase: TouchPhase) {
        guard let runtime else { return }

        let events = touches.compactMap { touch -> (touch: UITouch, id: Int)? in
            let identifier = stableTouchIdentifier(for: touch, createIfNeeded: true)
            return (touch, identifier)
        }
        .sorted(by: { $0.id < $1.id })

        for entry in events {
            let touch = entry.touch
            let rawTouch = RawTouchEvent(
                id: entry.id,
                location: touch.location(in: self),
                previousLocation: phase == .began ? nil : touch.previousLocation(in: self)
            )

            switch phase {
            case .began:
                runtime.onRawInput(.touchBegan(rawTouch))
            case .moved:
                runtime.onRawInput(.touchMoved(rawTouch))
            case .ended:
                runtime.onRawInput(.touchEnded(rawTouch))
                releaseTouchIdentifier(for: touch)
            case .cancelled:
                runtime.onRawInput(.touchCancelled(rawTouch))
                releaseTouchIdentifier(for: touch)
            case .stationary:
                break
            }
        }
    }

    private func forwardPresses(_ presses: Set<UIPress>, isDown: Bool) {
        guard let runtime else { return }

        let keyCodes = presses.compactMap(keyCode(for:)).sorted(by: { $0.rawValue < $1.rawValue })

        for keyCode in keyCodes {
            if isDown {
                runtime.onRawInput(.keyDown(keyCode))
            } else {
                runtime.onRawInput(.keyUp(keyCode))
            }
        }
    }

    private func stableTouchIdentifier(for touch: UITouch, createIfNeeded: Bool) -> Int {
        let objectIdentifier = ObjectIdentifier(touch)

        if let existingIdentifier = touchIdentifiers[objectIdentifier] {
            return existingIdentifier
        }

        let newIdentifier = nextTouchIdentifier
        nextTouchIdentifier += 1

        if createIfNeeded {
            touchIdentifiers[objectIdentifier] = newIdentifier
        }

        return newIdentifier
    }

    private func releaseTouchIdentifier(for touch: UITouch) {
        touchIdentifiers.removeValue(forKey: ObjectIdentifier(touch))
    }

    private func resetTouchTracking() {
        touchIdentifiers.removeAll(keepingCapacity: true)
        nextTouchIdentifier = 1
    }

    private func keyCode(for press: UIPress) -> KeyCode? {
        guard let key = press.key else {
            return nil
        }

        return KeyCode(numericCast(key.keyCode.rawValue))
    }
}
#endif
