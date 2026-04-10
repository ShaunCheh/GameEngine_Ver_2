import Foundation
import Metal
import MetalKit
import QuartzCore

/// Wraps a host-owned render target that is valid for one onscreen submission.
/// Callers must not cache the drawable across frames or try to present it more
/// than once.
struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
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
