import Foundation
import Metal
import MetalKit
import QuartzCore

/// Wraps a host-owned render target that is valid for one onscreen submission.
/// Callers must not cache the drawable across frames or try to present it more
/// than once. Depth stays host-configured as well so every scene / overlay pass
/// still flows through the same combined render pass and single `present`.
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
    var depthStencilPixelFormat: MTLPixelFormat
}

@MainActor
final class MetalContext {
    let device: MTLDevice
    let commandQueue: MTLCommandQueue

    init?(device: MTLDevice?) {
        guard let device = device ?? MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
    }
}
