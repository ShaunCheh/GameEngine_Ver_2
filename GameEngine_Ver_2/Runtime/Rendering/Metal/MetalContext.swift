import Foundation
import Metal
import MetalKit
import QuartzCore

struct MetalRenderTarget {
    var renderPassDescriptor: MTLRenderPassDescriptor
    var drawable: CAMetalDrawable
    var colorPixelFormat: MTLPixelFormat
}

@MainActor
protocol MetalRenderTargetProviding: AnyObject {
    var metalDevice: MTLDevice? { get }
    func currentMetalRenderTarget() -> MetalRenderTarget?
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
