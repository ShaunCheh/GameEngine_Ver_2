import Foundation

@MainActor
final class VirtualControlsMetalRenderer {
    // Stage 0 reserves the final virtual-controls renderer ownership point so
    // later stages can move virtualControls caching and Metal overlay encoding
    // here without renaming files or platform assembly again. Stage 1 keeps
    // the MetalComposableRenderer contract separate so this type can adopt it
    // during the real split without changing its final file boundary.
}
